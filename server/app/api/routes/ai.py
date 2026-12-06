from __future__ import annotations

import json
import re

from fastapi import APIRouter, Depends, HTTPException, status

from app.api.deps import get_current_user
from app.core.config import settings
from app.db.models import User
from app.schemas.ai import (
    AiStatusOut,
    ChatOut,
    ChatRequest,
    DefineOut,
    DefineRequest,
    SuggestOut,
    SuggestPronunciation,
    SuggestRequest,
    SuggestStyle,
    SuggestYours,
    TranslateOut,
    TranslateRequest,
)
from app.services import ecdict, volc_llm

router = APIRouter(prefix="/ai", tags=["ai"])

_TRANSLATE_SYSTEM = (
    "You translate English into natural Simplified Chinese for language learners. "
    "Output ONLY the Chinese translation. No quotes, labels, or explanations."
)

_DEFINE_SYSTEM = (
    "You are an English dictionary for Chinese learners. "
    "Given one English word or short phrase, reply in EXACTLY this format:\n"
    "MEANING: <concise Simplified Chinese gloss, one short line>\n"
    "PHONETIC: <IPA like /ˈæpl/, or empty if unsure>\n"
    "No other text."
)

_SUGGEST_SYSTEM = """You are an English coach for Chinese learners.
Given the learner's English sentence, reply with ONLY valid JSON (no markdown):
{
  "yours": {"en": "original English", "zh": "Simplified Chinese translation", "native_comment": "one short Chinese comment on naturalness"},
  "styles": {
    "natural": {"en": "more natural spoken rewrite", "zh": "Chinese", "analysis": ["up to 3 short Chinese bullets"]},
    "formal": {"en": "more formal rewrite", "zh": "Chinese", "analysis": ["up to 3 short Chinese bullets"]}
  },
  "pronunciation": {"tips": ["up to 3 Chinese pronunciation tips"], "highlight_words": ["key English words for stress/linking"]}
}
Keep rewrites faithful to meaning. analysis/tips max 3 items each.
highlight_words max 6. Chinese for zh/native_comment/analysis/tips.
"""


@router.get("/status", response_model=AiStatusOut)
async def ai_status(_: User = Depends(get_current_user)):
    return AiStatusOut(
        configured=volc_llm.is_configured() or ecdict.is_configured(),
        model_id=settings.volc_ark_model_id if volc_llm.is_configured() else "",
    )


@router.post("/chat", response_model=ChatOut)
async def chat(body: ChatRequest, _: User = Depends(get_current_user)):
    if not volc_llm.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="大模型未配置，请在服务端填写 VOLC_ARK_API_KEY / VOLC_ARK_MODEL_ID",
        )
    try:
        reply = await volc_llm.chat(
            messages=[m.model_dump() for m in body.messages],
            system_prompt=body.system_prompt,
            focus_word=body.focus_word,
            temperature=body.temperature,
        )
    except volc_llm.VolcLlmNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_llm.VolcLlmError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return ChatOut(reply=reply, model=settings.volc_ark_model_id)


@router.post("/translate", response_model=TranslateOut)
async def translate(body: TranslateRequest, _: User = Depends(get_current_user)):
    if not volc_llm.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="大模型未配置，请在服务端填写 VOLC_ARK_API_KEY / VOLC_ARK_MODEL_ID",
        )
    text = body.text.strip()
    if not text:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="文本不能为空")
    try:
        translation = await volc_llm.chat(
            messages=[{"role": "user", "content": text}],
            system_prompt=_TRANSLATE_SYSTEM,
            temperature=0.2,
        )
    except volc_llm.VolcLlmNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_llm.VolcLlmError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return TranslateOut(translation=translation, model=settings.volc_ark_model_id)


def _parse_define_reply(raw: str, *, word: str) -> DefineOut:
    meaning = ""
    phonetic = ""
    for line in raw.splitlines():
        s = line.strip()
        if not s:
            continue
        lower = s.lower()
        if lower.startswith("meaning:"):
            meaning = s.split(":", 1)[1].strip()
        elif lower.startswith("phonetic:"):
            phonetic = s.split(":", 1)[1].strip()
    if not meaning:
        meaning = raw.strip()
    return DefineOut(
        word=word,
        meaning=meaning,
        phonetic=phonetic,
        phonetic_uk=phonetic,
        phonetic_us=phonetic,
        model=settings.volc_ark_model_id,
        source="llm",
    )


def _define_from_ecdict(word: str) -> DefineOut | None:
    entry = ecdict.lookup(word)
    if entry is None:
        return None
    tags = entry.tags
    if entry.pos:
        tags = f"{entry.pos} · {tags}" if tags else entry.pos
    return DefineOut(
        word=entry.word,
        meaning=entry.meaning,
        phonetic=entry.phonetic,
        phonetic_uk=entry.phonetic,
        phonetic_us=entry.phonetic,
        tags=tags,
        model="ecdict",
        source="ecdict",
    )


@router.post("/define", response_model=DefineOut)
async def define_word(body: DefineRequest, _: User = Depends(get_current_user)):
    word = body.word.strip()
    if not word:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="单词不能为空")

    # 优先本地 ECDICT，未命中再走大模型
    local = _define_from_ecdict(word)
    if local is not None:
        return local

    if not volc_llm.is_configured():
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="词库未收录该词，且大模型未配置",
        )
    try:
        raw = await volc_llm.chat(
            messages=[{"role": "user", "content": word}],
            system_prompt=_DEFINE_SYSTEM,
            temperature=0.2,
        )
    except volc_llm.VolcLlmNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_llm.VolcLlmError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return _parse_define_reply(raw, word=word)


def _extract_json_object(raw: str) -> dict | None:
    text = raw.strip()
    if text.startswith("```"):
        lines = text.splitlines()
        if len(lines) >= 3:
            text = "\n".join(lines[1:-1]).strip()
            if text.lower().startswith("json"):
                text = text[4:].strip()
    try:
        data = json.loads(text)
        if isinstance(data, dict):
            return data
    except json.JSONDecodeError:
        pass
    match = re.search(r"\{.*\}", text, flags=re.DOTALL)
    if not match:
        return None
    try:
        data = json.loads(match.group(0))
    except json.JSONDecodeError:
        return None
    return data if isinstance(data, dict) else None


def _style_from_dict(raw: object, *, fallback_en: str) -> SuggestStyle:
    if not isinstance(raw, dict):
        return SuggestStyle(en=fallback_en)
    analysis_raw = raw.get("analysis")
    analysis: list[str] = []
    if isinstance(analysis_raw, list):
        for item in analysis_raw[:3]:
            if isinstance(item, str) and item.strip():
                analysis.append(item.strip())
    en = str(raw.get("en") or "").strip() or fallback_en
    zh = str(raw.get("zh") or "").strip()
    return SuggestStyle(en=en, zh=zh, analysis=analysis)


def _parse_suggest_reply(raw: str, *, text: str) -> SuggestOut:
    data = _extract_json_object(raw) or {}
    yours_raw = data.get("yours") if isinstance(data.get("yours"), dict) else {}
    styles_raw = data.get("styles") if isinstance(data.get("styles"), dict) else {}
    pron_raw = (
        data.get("pronunciation") if isinstance(data.get("pronunciation"), dict) else {}
    )

    yours_en = str(yours_raw.get("en") or "").strip() or text
    yours = SuggestYours(
        en=yours_en,
        zh=str(yours_raw.get("zh") or "").strip(),
        native_comment=str(yours_raw.get("native_comment") or "").strip(),
    )
    natural = _style_from_dict(styles_raw.get("natural"), fallback_en=yours_en)
    formal = _style_from_dict(styles_raw.get("formal"), fallback_en=yours_en)

    tips: list[str] = []
    tips_raw = pron_raw.get("tips")
    if isinstance(tips_raw, list):
        for item in tips_raw[:3]:
            if isinstance(item, str) and item.strip():
                tips.append(item.strip())

    highlights: list[str] = []
    hw_raw = pron_raw.get("highlight_words")
    if isinstance(hw_raw, list):
        for item in hw_raw[:6]:
            if isinstance(item, str) and item.strip():
                highlights.append(item.strip())

    return SuggestOut(
        yours=yours,
        natural=natural,
        formal=formal,
        pronunciation=SuggestPronunciation(tips=tips, highlight_words=highlights),
        model=settings.volc_ark_model_id,
    )


@router.post("/suggest", response_model=SuggestOut)
async def suggest_sentence(body: SuggestRequest, _: User = Depends(get_current_user)):
    if not volc_llm.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="大模型未配置，请在服务端填写 VOLC_ARK_API_KEY / VOLC_ARK_MODEL_ID",
        )
    text = body.text.strip()
    if not text:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="文本不能为空")
    try:
        raw = await volc_llm.chat(
            messages=[{"role": "user", "content": text}],
            system_prompt=_SUGGEST_SYSTEM,
            temperature=0.3,
        )
    except volc_llm.VolcLlmNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except volc_llm.VolcLlmError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    return _parse_suggest_reply(raw, text=text)
