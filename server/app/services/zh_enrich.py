"""Fill missing Chinese glosses for imported word entries (ECDICT then LLM)."""

from __future__ import annotations

import logging
import re

from app.db.models import WordEntryKind
from app.services import ecdict, volc_llm
from app.services.content_import import ParsedEntry, ParsedUnit

logger = logging.getLogger(__name__)

last_error = ""


def _note_error(exc: Exception) -> None:
    global last_error
    text = str(exc)
    if "overdue" in text.lower() or "欠费" in text:
        last_error = "大模型账户欠费，短语和句子暂时无法自动翻译"
    elif not last_error:
        last_error = text[:180]

_BATCH = 20
_POS_PREFIX_RE = re.compile(r"^[a-z]+\.\s*", re.I)
_LABEL = (
    r"澳新口|美口|英口|美俚|英俚|非正式|正式|书面|口语|"
    r"口|俗|俚|谚|古|旧|方|喻|贬|褒|谑|粗|忌|"
    r"美|英|澳|苏格兰|爱尔兰|"
    r"计|医|化|物|数|法|经|军|体|音|宗|哲|心|生|地|天|网络"
)
_LEAD_LABEL_RE = re.compile(rf"^[\[【（(]\s*(?:{_LABEL})\s*[\]】）)]\s*")
_TRAIL_NOTE_RE = re.compile(
    r"\s*[（(]\s*(?:"
    r"尤指[^）)]*|"
    r"等于[^）)]*|"
    r"[^）)]*的复数(?:形式)?|"
    r"[^）)]*的过去式(?:和过去分词)?|"
    r"[^）)]*过去分词|"
    r"[^）)]*的最高级|"
    r"[^）)]*的比较级|"
    r"[^）)]*的ing形式|"
    r"[A-Za-z][A-Za-z0-9 .,'’/\-]{1,80}"
    r")\s*[）)]\s*$"
)
_WEAK_GLOSS = {"", "人名", "的", "容器"}
# 闪卡角色名：词典常收到别的义项，小学课本按人名处理。
_FLASHCARD_NAME_ZH = {
    "monty": "蒙蒂",
    "stella": "斯特拉",
    "alex": "亚历克斯",
    "lenny": "莱尼",
    "meera": "米拉",
}
_PAST_IRREGULAR = {
    key
    for key in ecdict._IRREGULAR_STEMS
    if key not in {"children", "feet", "mice", "men", "women", "teeth"}
}
_PLURAL_IRREGULAR = {"children", "feet", "mice", "men", "women", "teeth"}
_NOT_ING = {
    "morning",
    "evening",
    "during",
    "ceiling",
    "pudding",
    "sibling",
    "something",
    "anything",
    "nothing",
    "everything",
    "king",
    "ring",
    "spring",
    "string",
    "wing",
    "thing",
}
_MARK_SUFFIXES = ("（过去式）", "（过去式，复数）", "（复数）", "（正在）")


def clean_generated_zh(zh: str) -> str:
    """只去掉自动释义里的用法标签和补充尾巴，不剥普通括号。"""
    original = (zh or "").strip()
    if not original:
        return ""
    text = _POS_PREFIX_RE.sub("", original).strip()
    for _ in range(3):
        nxt = _LEAD_LABEL_RE.sub("", text).strip()
        if nxt == text:
            break
        text = nxt
    prev = None
    while prev != text:
        prev = text
        text = _TRAIL_NOTE_RE.sub("", text).strip()
    if text in _WEAK_GLOSS or not re.search(r"[\u4e00-\u9fff]", text):
        return original[:256]
    return text[:256]


def short_zh_from_ecdict(meaning: str) -> str:
    first = (meaning or "").split("\n")[0].strip()
    first = _POS_PREFIX_RE.sub("", first)
    for sep in (";", "；", ",", "，"):
        if sep in first:
            first = first.split(sep, 1)[0].strip()
            break
    return first[:256]


def learner_short_zh(
    meaning: str,
    *,
    prefer_verb: bool = False,
    prefer_adj: bool = False,
    prefer_aux: bool = False,
) -> str:
    lines = [ln.strip() for ln in (meaning or "").splitlines() if ln.strip()]
    usable = [
        ln
        for ln in lines
        if not ecdict.entry_unsuitable_for_learner(
            ecdict.EcdictEntry(word="", phonetic="", meaning=ln, pos="", tags="")
        )
    ]
    pool = usable or lines
    source = pool[0] if pool else ""
    if prefer_aux:
        for ln in pool:
            if re.match(r"^aux\.", ln, re.I):
                source = ln
                break
    elif prefer_verb:
        for ln in pool:
            if re.match(r"^(v|vt|vi)\.", ln, re.I):
                source = ln
                break
    elif prefer_adj:
        for ln in pool:
            if re.match(r"^(a|adj)\.", ln, re.I):
                source = ln
                break
    return clean_generated_zh(short_zh_from_ecdict(source))


def inflection_label(en: str, hit_word: str = "") -> str:
    """给真正的过去式、复数、正在进行加短标记，避免和原形共用一个释义。"""
    surface = (en or "").strip().lower()
    stem = (hit_word or "").strip().lower()
    if not surface or " " in surface:
        return ""
    if surface == "were":
        return "过去式，复数"
    if surface == "was" or surface in _PAST_IRREGULAR:
        return "过去式"
    hit = ecdict.lookup_for_learner(surface)
    hit_word = ((hit.word if hit else "") or stem).strip().lower()
    used_stem = bool(hit_word and hit_word != surface)
    if surface.endswith("ed") and used_stem:
        return "过去式"
    if surface.endswith("ing") and len(surface) > 5 and surface not in _NOT_ING:
        exact = ecdict.lookup(surface)
        ing_note = bool(
            exact
            and ("ing形式" in (exact.meaning or "") or "现在分词" in (exact.meaning or ""))
        )
        stem_entry = hit if used_stem and hit is not None else ecdict.learner_stem_entry(surface)
        same_as_stem = False
        if stem_entry is not None and exact is not None:
            same_as_stem = ecdict._glosses_overlap(exact, stem_entry)
        if used_stem or ing_note or (
            stem_entry is not None
            and ecdict.entry_has_verb_sense(stem_entry)
            and same_as_stem
        ):
            return "正在"
    if surface in ecdict._PLURAL_ONLY:
        return ""
    exact = ecdict.lookup(surface)
    plural_note = bool(exact and "的复数" in (exact.meaning or ""))
    plural_form = surface in _PLURAL_IRREGULAR or surface.endswith(
        ("s", "es", "ies", "ves")
    )
    stem_entry = hit if used_stem and hit is not None else None
    plural_from_stem = used_stem and (
        stem_entry is None or not ecdict.stem_looks_like_verb(stem_entry)
    )
    if plural_form and (plural_note or plural_from_stem):
        return "复数"
    return ""


def with_inflection_mark(en: str, zh: str, hit_word: str = "") -> str:
    text = (zh or "").strip()
    if not text:
        return ""
    if "/" in (en or ""):
        return text[:256]
    for suffix in _MARK_SUFFIXES:
        if text.endswith(suffix):
            text = text[: -len(suffix)].strip()
            break
    label = inflection_label(en, hit_word)
    if not label:
        return text[:256]
    marked = f"{text}（{label}）"
    return marked[:256]


def apply_ecdict(entry: ParsedEntry) -> bool:
    """Try local dict for single-word entries. Returns True if zh filled."""
    if (entry.zh or "").strip():
        return True
    en = (entry.en or "").strip()
    if not en or " " in en or entry.kind == WordEntryKind.sentence:
        return False
    name_zh = _FLASHCARD_NAME_ZH.get(en.lower())
    if name_zh:
        entry.zh = name_zh
        return True
    hit = ecdict.lookup_for_learner(en)
    if hit is None:
        return False
    surface = en.strip().lower()
    stemmed = (hit.word or "").strip().lower() not in {"", surface}
    prefer_verb = stemmed and (
        surface.endswith(("ed", "ing")) or surface in ecdict._IRREGULAR_STEMS
    )
    prefer_adj = stemmed and surface.endswith(("er", "est", "ier", "iest"))
    zh = learner_short_zh(
        hit.meaning,
        prefer_verb=prefer_verb,
        prefer_adj=prefer_adj and not prefer_verb,
        prefer_aux=surface in {"can", "could", "must", "should"},
    )
    if not zh:
        return False
    entry.zh = with_inflection_mark(en, zh, hit.word)
    if not (entry.ipa_uk or "").strip():
        from app.services.word_ipa import dictionary_ipa

        entry.ipa_uk = dictionary_ipa(en, entry.zh)[:128]
    return True


async def enrich_parsed_entries(entries: list[ParsedEntry]) -> int:
    """Fill blank zh via ECDICT then LLM. Returns how many were filled."""
    return await enrich_parsed_units([ParsedUnit(title="", entries=entries)])


async def enrich_parsed_units(units: list[ParsedUnit]) -> int:
    """Fill flashcard glosses unit by unit so the model can see nearby words."""
    entries = [e for u in units for e in u.entries]
    if not entries:
        return 0
    global last_error
    last_error = ""
    filled = 0
    for entry in entries:
        if (entry.zh or "").strip():
            continue
        if apply_ecdict(entry):
            filled += 1

    if volc_llm.is_configured():
        for unit in units:
            filled += await _llm_refine_unit(unit)
    else:
        pending = [e for e in entries if not (e.zh or "").strip()]
        if pending:
            last_error = "大模型未配置，短语和句子暂时无法自动翻译"
            logger.warning("zh enrich: %s entries still missing zh and LLM unset", len(pending))

    pending = [e for e in entries if not (e.zh or "").strip()]
    if not pending:
        return filled
    if not volc_llm.is_configured():
        return filled

    for i in range(0, len(pending), _BATCH):
        chunk = pending[i : i + _BATCH]
        filled += await _llm_fill_chunk(chunk)
    return filled


async def _llm_refine_unit(unit: ParsedUnit) -> int:
    targets = [
        e
        for e in unit.entries
        if (e.en or "").strip() and e.kind != WordEntryKind.sentence
    ]
    if not targets:
        return 0
    lines = []
    for idx, entry in enumerate(targets):
        current = (entry.zh or "").strip() or "（尚无）"
        lines.append(f"{idx + 1}. {entry.en}  当前释义：{current}")
    neighbors = "、".join(e.en for e in unit.entries if (e.en or "").strip())
    prompt = (
        "这是小学英语教材的一个单元。请给每个英文一个简短中文释义，必须符合本单元主题和小学生课本用法。\n"
        "如果当前释义已经正确，就原样返回。不要输出词典标签、复数说明或英文注释。\n"
        "只返回 JSON 数组，元素格式 {\"i\":序号,\"zh\":\"中文\"}，不要 markdown。\n"
        f"单元：{unit.title or '未命名'}\n"
        f"本单元全部英文：{neighbors}\n"
        + "\n".join(lines)
    )
    try:
        raw = await volc_llm.chat(
            messages=[{"role": "user", "content": prompt}],
            system_prompt=(
                "You write short Simplified Chinese glosses for primary-school English flashcards. "
                "Use the unit context. Output ONLY a JSON array."
            ),
            temperature=0.2,
        )
    except Exception as exc:  # noqa: BLE001
        _note_error(exc)
        logger.warning("zh enrich unit refine failed unit=%s: %s", unit.title, exc)
        return 0

    mapping = _parse_zh_json(raw)
    done = 0
    for idx, entry in enumerate(targets):
        zh = (mapping.get(idx + 1) or mapping.get(entry.en.strip().lower()) or "").strip()
        if not zh:
            continue
        cleaned = clean_generated_zh(zh) or zh
        hit = ecdict.lookup_for_learner(entry.en)
        marked = with_inflection_mark(entry.en, cleaned, hit.word if hit else "")
        if marked != (entry.zh or "").strip():
            entry.zh = marked
            done += 1
    return done


async def _llm_fill_chunk(chunk: list[ParsedEntry]) -> int:
    lines = "\n".join(f"{idx + 1}. {e.en}" for idx, e in enumerate(chunk))
    prompt = (
        "将下列英文译为简体中文。单词和短语给短释义，句子给完整自然的中文翻译。\n"
        "只返回 JSON 数组，元素格式 {\"i\":序号,\"zh\":\"中文\"}，不要 markdown。\n"
        f"{lines}"
    )
    try:
        raw = await volc_llm.chat(
            messages=[{"role": "user", "content": prompt}],
            system_prompt=(
                "You translate English into natural Simplified Chinese glosses "
                "for young learners. Output ONLY a JSON array."
            ),
            temperature=0.2,
        )
    except Exception as exc:  # noqa: BLE001
        _note_error(exc)
        logger.warning("zh enrich LLM failed: %s", exc)
        return 0

    mapping = _parse_zh_json(raw)
    done = 0
    for idx, entry in enumerate(chunk):
        zh = (mapping.get(idx + 1) or mapping.get(entry.en.strip().lower()) or "").strip()
        if not zh:
            # fallback: single-item translate
            try:
                zh = (
                    await volc_llm.chat(
                        messages=[{"role": "user", "content": entry.en}],
                        system_prompt=(
                            "Translate English into natural Simplified Chinese for learners. "
                            "Output ONLY the Chinese. No quotes."
                        ),
                        temperature=0.2,
                    )
                ).strip()
            except Exception as exc:  # noqa: BLE001
                logger.warning("zh enrich single failed en=%s: %s", entry.en, exc)
                continue
        if zh:
            cleaned = clean_generated_zh(zh) or zh
            hit = ecdict.lookup_for_learner(entry.en)
            entry.zh = with_inflection_mark(entry.en, cleaned, hit.word if hit else "")
            done += 1
    return done


def _parse_zh_json(raw: str) -> dict[int | str, str]:
    import json

    text = (raw or "").strip()
    if text.startswith("```"):
        lines = text.splitlines()
        if len(lines) >= 3:
            text = "\n".join(lines[1:-1]).strip()
            if text.lower().startswith("json"):
                text = text[4:].strip()
    data = None
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        m = re.search(r"\[.*\]", text, flags=re.DOTALL)
        if m:
            try:
                data = json.loads(m.group(0))
            except json.JSONDecodeError:
                data = None
    out: dict[int | str, str] = {}
    if not isinstance(data, list):
        return out
    for item in data:
        if not isinstance(item, dict):
            continue
        zh = str(item.get("zh") or "").strip()
        if not zh:
            continue
        if "i" in item:
            try:
                out[int(item["i"])] = zh
            except (TypeError, ValueError):
                pass
        en = str(item.get("en") or "").strip().lower()
        if en:
            out[en] = zh
    return out
