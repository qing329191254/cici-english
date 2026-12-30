"""阿里云智能科教 / 先声口语评测：授权 + HTTP 文件评测。"""

from __future__ import annotations

import hashlib
import json
import logging
import time
import uuid
from dataclasses import dataclass
from threading import Lock
from typing import Any

import httpx

from app.core.config import settings
from app.services.speak_text import speakable_text

logger = logging.getLogger(__name__)

_warrant_cache: dict[str, tuple[str, float]] = {}
_warrant_lock = Lock()


class OralEvalNotConfiguredError(RuntimeError):
    pass


class OralEvalError(RuntimeError):
    def __init__(self, message: str, *, detail: Any = None):
        super().__init__(message)
        self.detail = detail


@dataclass(frozen=True)
class OralPhonemeScore:
    symbol: str
    ipa: str
    score: int
    error: bool = False


@dataclass(frozen=True)
class OralEvalResult:
    overall: int
    rank: int
    accuracy: int | None
    fluency: int | None
    integrity: int | None
    pronunciation: int | None
    rhythm: int | None
    core_type: str
    ref_text: str
    warrant_id: str
    record_id: str | None
    raw: dict[str, Any]
    phonemes: tuple[OralPhonemeScore, ...] = ()


def is_configured() -> bool:
    return bool(settings.aicontent_app_id and settings.aicontent_app_secret)


def _require_configured() -> None:
    if not is_configured():
        raise OralEvalNotConfiguredError(
            "口语评测未配置：请在 server/.env 填写 AICONTENT_APP_ID / AICONTENT_APP_SECRET"
        )


def _md5_hex(text: str) -> str:
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def _sha1_hex(text: str) -> str:
    return hashlib.sha1(text.encode("utf-8")).hexdigest()


def authorize_request_sign(
    *,
    app_id: str,
    timestamp: str,
    user_id: str,
    user_client_ip: str,
    app_secret: str,
) -> str:
    """官方示例：含 app_secret 的字段按 key 排序后 MD5(k=v&...)."""
    params = {
        "appid": app_id,
        "timestamp": timestamp,
        "user_id": user_id,
        "user_client_ip": user_client_ip,
        "app_secret": app_secret,
    }
    query = "&".join(f"{k}={params[k]}" for k in sorted(params))
    return _md5_hex(query)


def _flatten_param_leaves(param: dict[str, Any]) -> dict[str, Any]:
    flat: dict[str, Any] = {}
    for section in param.values():
        if not isinstance(section, dict):
            continue
        for key, value in section.items():
            if key == "signature":
                continue
            flat[key] = value
    return flat


def param_signature(param: dict[str, Any]) -> str:
    """评测包 signature：param 叶子字段按 key 字典序 MD5(k=v&...)."""
    flat = _flatten_param_leaves(param)
    query = "&".join(f"{k}={flat[k]}" for k in sorted(flat))
    return _md5_hex(query)


def infer_core_type(ref_text: str, core_type: str | None = None) -> str:
    if core_type and core_type.strip():
        return core_type.strip()
    text = " ".join(ref_text.strip().split())
    if not text:
        return "en.word.score"
    # 多词/带标点按句子；单词按词
    if " " in text or any(ch in text for ch in ".,!?;:"):
        return "en.sent.score"
    return "en.word.score"


async def get_warrant(*, user_id: str, user_client_ip: str) -> tuple[str, int]:
    """获取 warrant_id；同 user 在有效期内复用。返回 (warrant_id, expire_at)。"""
    _require_configured()
    uid = user_id.strip() or "anonymous"
    ip = (user_client_ip or "").strip() or "127.0.0.1"
    now = time.time()

    with _warrant_lock:
        cached = _warrant_cache.get(uid)
        if cached and cached[1] - 60 > now:
            return cached[0], int(cached[1])

    timestamp = str(int(now))
    sign = authorize_request_sign(
        app_id=settings.aicontent_app_id,
        timestamp=timestamp,
        user_id=uid,
        user_client_ip=ip,
        app_secret=settings.aicontent_app_secret,
    )
    form = {
        "appid": settings.aicontent_app_id,
        "timestamp": timestamp,
        "user_id": uid,
        "user_client_ip": ip,
        "request_sign": sign,
        "warrant_available": str(settings.aicontent_warrant_ttl_seconds),
    }

    async with httpx.AsyncClient(timeout=20.0) as client:
        resp = await client.post(settings.aicontent_auth_url, data=form)

    try:
        payload = resp.json()
    except Exception as exc:  # noqa: BLE001
        raise OralEvalError(
            f"授权接口返回非 JSON（HTTP {resp.status_code}）",
            detail=resp.text[:500],
        ) from exc

    code = payload.get("code")
    if code != 0:
        raise OralEvalError(
            payload.get("msg") or payload.get("message") or "口语评测授权失败",
            detail=payload,
        )

    data = payload.get("data") or {}
    warrant_id = data.get("warrant_id")
    expire_at = int(data.get("expire_at") or (now + settings.aicontent_warrant_ttl_seconds))
    if not warrant_id:
        raise OralEvalError("授权成功但未返回 warrant_id", detail=payload)

    with _warrant_lock:
        _warrant_cache[uid] = (warrant_id, float(expire_at))
    return warrant_id, expire_at


def _build_eval_text(
    *,
    warrant_id: str,
    user_id: str,
    core_type: str,
    ref_text: str,
    audio_type: str,
    sample_rate: int,
    connect_id: str,
    request_id: str,
    token_id: str,
) -> str:
    timestamp = str(int(time.time()))
    app_id = settings.aicontent_app_id
    sig = _sha1_hex(f"{app_id}{timestamp}{settings.aicontent_app_secret}")

    connect_param: dict[str, Any] = {
        "app": {
            "applicationId": app_id,
            "timestamp": timestamp,
            "userId": user_id,
            "sig": sig,
            "warrantId": warrant_id,
            "connect_id": connect_id,
        },
        "sdk": {
            "source": 7,
            "version": 1,
            "protocol": 2,
        },
    }
    connect_param["app"]["signature"] = param_signature(connect_param)

    start_param: dict[str, Any] = {
        "app": {
            "applicationId": app_id,
            "timestamp": timestamp,
            "userId": user_id,
            "sig": sig,
            "warrantId": warrant_id,
            "connect_id": connect_id,
        },
        "audio": {
            "sampleBytes": 2,
            "sampleRate": sample_rate,
            "channel": 1,
            "audioType": audio_type,
        },
        "request": {
            "tokenId": token_id,
            "precision": 0.5,
            "rank": 100,
            "refText": ref_text,
            "coreType": core_type,
            "request_id": request_id,
            # 音素检错。不传 accent，英音和美音都接受。
            "phdet": 1,
        },
    }
    start_param["app"]["signature"] = param_signature(start_param)

    body = {
        "connect": {"cmd": "connect", "param": connect_param},
        "start": {"cmd": "start", "param": start_param},
    }
    return json.dumps(body, ensure_ascii=False, separators=(",", ":"))


def _safe_int(value: Any) -> int | None:
    if value is None:
        return None
    try:
        return int(round(float(value)))
    except (TypeError, ValueError):
        return None


# 引擎内部音素 → 展示用 IPA（优先美式 KK / IPA88）
_PHONE_TO_IPA: dict[str, str] = {
    "ih": "ɪ",
    "ix": "ɪ",
    "ax": "ə",
    "ah": "ʌ",
    "ao": "ɔ",
    "aa": "ɑ",
    "ae": "æ",
    "eh": "ɛ",
    "ey": "eɪ",
    "ay": "aɪ",
    "oy": "ɔɪ",
    "aw": "aʊ",
    "ow": "oʊ",
    "uw": "u",
    "uh": "ʊ",
    "er": "ɜ",
    "iy": "i",
    "y": "j",
    "hh": "h",
    "ng": "ŋ",
    "sh": "ʃ",
    "zh": "ʒ",
    "ch": "tʃ",
    "jh": "dʒ",
    "th": "θ",
    "dh": "ð",
    "dx": "ɾ",
    "ir": "ɪr",
    "ur": "ʊr",
    "ar": "ɑr",
    "or": "ɔr",
    "y uw": "ju",
    "ao r": "ɔr",
    "aa r": "ɑr",
    "ih r": "ɪr",
    "eh r": "ɛr",
    "uh r": "ʊr",
}


def phone_to_ipa(symbol: str) -> str:
    raw = (symbol or "").strip()
    if not raw:
        return ""
    key = raw.lower()
    if key in _PHONE_TO_IPA:
        return _PHONE_TO_IPA[key]
    # 已是 IPA / 单字母辅音等，原样展示
    return raw.replace("_", "")


def extract_phonemes(details: Any) -> tuple[OralPhonemeScore, ...]:
    """从 result.details 抽出音素得分（单词/句子均兼容）。"""
    if not isinstance(details, list):
        return ()
    out: list[OralPhonemeScore] = []
    for item in details:
        if not isinstance(item, dict):
            continue
        phones = item.get("phone")
        # 句子评测偶发嵌套 words → phone
        if not isinstance(phones, list):
            nested = item.get("words") or item.get("details")
            if isinstance(nested, list):
                out.extend(extract_phonemes(nested))
            continue
        for phone in phones:
            if not isinstance(phone, dict):
                continue
            symbol = str(phone.get("char") or "").strip()
            score = _safe_int(phone.get("score"))
            if not symbol or score is None:
                continue
            # 跳过静音等标记
            if symbol in {"sil", "sp", "spn", "SIL", "SP"}:
                continue
            err = phone.get("pherr")
            out.append(
                OralPhonemeScore(
                    symbol=symbol,
                    ipa=phone_to_ipa(symbol),
                    score=max(0, min(100, score)),
                    error=err in (1, "1", True),
                )
            )
    return tuple(out)


def _parse_eval_payload(
    payload: dict[str, Any],
    *,
    core_type: str,
    ref_text: str,
    warrant_id: str,
) -> OralEvalResult:
    if "errId" in payload and payload.get("errId") not in (0, None, "0"):
        raise OralEvalError(
            payload.get("error") or payload.get("message") or f"评测失败 errId={payload.get('errId')}",
            detail=payload,
        )

    result = payload.get("result")
    if not isinstance(result, dict):
        # 部分错误也会包在顶层
        raise OralEvalError("评测结果缺少 result", detail=payload)

    overall = _safe_int(result.get("overall"))
    if overall is None:
        raise OralEvalError("评测结果缺少 overall 分数", detail=payload)

    phonemes = extract_phonemes(result.get("details"))

    return OralEvalResult(
        overall=max(0, min(100, overall)),
        rank=_safe_int(result.get("rank")) or 100,
        accuracy=_safe_int(result.get("accuracy")),
        fluency=_safe_int(result.get("fluency")),
        integrity=_safe_int(result.get("integrity")),
        pronunciation=_safe_int(result.get("pron") if "pron" in result else result.get("pronunciation")),
        rhythm=_safe_int(result.get("rhythm")),
        core_type=core_type,
        ref_text=ref_text,
        warrant_id=warrant_id,
        record_id=payload.get("recordId") or payload.get("record_id"),
        raw=payload,
        phonemes=phonemes,
    )


async def evaluate_audio(
    *,
    user_id: str,
    user_client_ip: str,
    ref_text: str,
    audio_bytes: bytes,
    audio_filename: str = "audio.wav",
    audio_content_type: str = "audio/wav",
    core_type: str | None = None,
    sample_rate: int = 16000,
) -> OralEvalResult:
    _require_configured()
    text = speakable_text(ref_text)
    if not text:
        raise OralEvalError("参考文本不能为空")
    if not audio_bytes:
        raise OralEvalError("音频内容为空")
    if len(audio_bytes) > 8 * 1024 * 1024:
        raise OralEvalError("音频过大（上限 8MB）")

    resolved_core = infer_core_type(text, core_type)
    warrant_id, _ = await get_warrant(user_id=user_id, user_client_ip=user_client_ip)

    connect_id = uuid.uuid4().hex
    request_id = uuid.uuid4().hex
    token_id = uuid.uuid4().hex

    name = (audio_filename or "audio.wav").lower()
    if name.endswith(".mp3"):
        audio_type = "mp3"
    elif name.endswith(".ogg") or name.endswith(".opus"):
        audio_type = "ogg"
    elif name.endswith(".pcm"):
        audio_type = "pcm"
    else:
        audio_type = "wav"

    text_field = _build_eval_text(
        warrant_id=warrant_id,
        user_id=user_id,
        core_type=resolved_core,
        ref_text=text,
        audio_type=audio_type,
        sample_rate=sample_rate,
        connect_id=connect_id,
        request_id=request_id,
        token_id=token_id,
    )

    base = settings.aicontent_eval_base_url.rstrip("/")
    url = (
        f"{base}/{resolved_core}"
        f"?appkey={settings.aicontent_app_id}"
        f"&connect_id={connect_id}"
        f"&request_id={request_id}"
        f"&warrant_id={warrant_id}"
    )

    files = {
        "text": (None, text_field, "application/json"),
        "audio": (audio_filename or f"audio.{audio_type}", audio_bytes, audio_content_type or "application/octet-stream"),
    }
    headers = {"Request-Index": "0"}

    async with httpx.AsyncClient(timeout=60.0) as client:
        resp = await client.post(url, files=files, headers=headers)

    try:
        payload = resp.json()
    except Exception as exc:  # noqa: BLE001
        raise OralEvalError(
            f"评测接口返回非 JSON（HTTP {resp.status_code}）",
            detail=resp.text[:800],
        ) from exc

    if not isinstance(payload, dict):
        raise OralEvalError("评测接口返回格式错误", detail=payload)

    if resp.status_code >= 400:
        raise OralEvalError(
            payload.get("message") or payload.get("msg") or f"评测 HTTP {resp.status_code}",
            detail=payload,
        )

    try:
        return _parse_eval_payload(
            payload,
            core_type=resolved_core,
            ref_text=text,
            warrant_id=warrant_id,
        )
    except OralEvalError:
        raise
    except Exception as exc:  # noqa: BLE001
        logger.exception("parse oral eval result failed")
        raise OralEvalError("解析评测结果失败", detail=payload) from exc
