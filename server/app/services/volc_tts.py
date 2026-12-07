"""豆包语音合成 3.0（HTTP 单向流式）：合成英文单词/短句发音。"""

from __future__ import annotations

import base64
import hashlib
import json
import logging
import os
import tempfile
import uuid
from pathlib import Path
from urllib.parse import quote

import httpx

from app.core.config import settings

logger = logging.getLogger(__name__)

_CACHE_DIR = Path(__file__).resolve().parents[2] / "data" / "tts_cache"


class VolcTtsNotConfiguredError(RuntimeError):
    pass


class VolcTtsError(RuntimeError):
    def __init__(self, message: str, *, detail: object = None):
        super().__init__(message)
        self.detail = detail


def is_configured() -> bool:
    return bool(settings.volc_speech_api_key and settings.volc_tts_voice_id)


def _require_configured() -> None:
    if not is_configured():
        raise VolcTtsNotConfiguredError(
            "TTS 未配置：请在 server/.env 填写 VOLC_SPEECH_API_KEY / VOLC_TTS_VOICE_ID"
        )


def _is_male(gender: str | None) -> bool:
    g = (gender or "").strip().lower()
    return g in {"male", "m", "男", "男音"}


def _is_uk(accent: str | None) -> bool:
    a = (accent or "").strip().lower()
    return a in {"uk", "en-gb", "英式", "英"}


def _is_global(accent: str | None) -> bool:
    a = (accent or "").strip().lower()
    return a in {"global", "general", "国际", "全球", "全球音"}


def _is_zh(language_code: str | None) -> bool:
    lang = (language_code or "").strip().lower().replace("_", "-")
    return lang in {"zh", "zh-cn", "zh-hans", "cmn-cn", "chinese"} or lang.startswith(
        "zh-"
    )


def resolve_voice_id(
    *,
    voice_id: str | None = None,
    gender: str | None = None,
    accent: str | None = None,
    language_code: str | None = None,
) -> str:
    if voice_id and voice_id.strip():
        return voice_id.strip()
    male = _is_male(gender)
    if _is_zh(language_code):
        if male:
            return (
                settings.volc_tts_voice_id_zh_male
                or settings.volc_tts_voice_id_zh
                or settings.volc_tts_voice_id
            )
        return settings.volc_tts_voice_id_zh or settings.volc_tts_voice_id
    uk = _is_uk(accent)
    global_accent = _is_global(accent)
    if male and uk:
        return (
            settings.volc_tts_voice_id_male_uk
            or settings.volc_tts_voice_id_male
            or settings.volc_tts_voice_id
        )
    if male and global_accent:
        return (
            settings.volc_tts_voice_id_male_global
            or settings.volc_tts_voice_id_male
            or settings.volc_tts_voice_id
        )
    if male:
        return settings.volc_tts_voice_id_male or settings.volc_tts_voice_id
    if uk:
        return settings.volc_tts_voice_id_uk or settings.volc_tts_voice_id
    if global_accent:
        return settings.volc_tts_voice_id_global or settings.volc_tts_voice_id
    return settings.volc_tts_voice_id


def resolve_language_code(*, language_code: str | None = None, accent: str | None = None) -> str:
    if language_code and language_code.strip():
        raw = language_code.strip()
        if _is_zh(raw):
            return "zh"
        return raw
    if _is_uk(accent):
        return "en-GB"
    # 美式 / 全球 / 默认
    return "en"


def _cache_key(
    *,
    text: str,
    voice_id: str,
    language_code: str,
    model_id: str,
    speed: float,
) -> str:
    # 语速量化到 0.05，避免浮点抖动导致缓存穿透
    speed_q = round(float(speed) * 20) / 20
    raw = "\n".join(
        [
            "v1",
            text,
            voice_id,
            language_code,
            model_id,
            f"{speed_q:.2f}",
            "mp3-24k-64k",
        ]
    )
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def _cache_path(key: str) -> Path:
    return _CACHE_DIR / f"{key}.mp3"


def _read_cache(key: str) -> bytes | None:
    path = _cache_path(key)
    try:
        if path.is_file() and path.stat().st_size > 0:
            return path.read_bytes()
    except OSError as exc:
        logger.warning("tts cache read failed: %s", exc)
    return None


def _write_cache(key: str, audio: bytes) -> None:
    if not audio:
        return
    try:
        _CACHE_DIR.mkdir(parents=True, exist_ok=True)
        path = _cache_path(key)
        fd, tmp_name = tempfile.mkstemp(prefix=".tts_", suffix=".mp3", dir=_CACHE_DIR)
        try:
            with os.fdopen(fd, "wb") as tmp:
                tmp.write(audio)
                tmp.flush()
                os.fsync(tmp.fileno())
            os.replace(tmp_name, path)
        except Exception:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
            raise
    except OSError as exc:
        logger.warning("tts cache write failed: %s", exc)


async def synthesize(
    *,
    text: str,
    voice_id: str | None = None,
    language_code: str | None = None,
    accent: str | None = None,
    gender: str | None = None,
    speed: float = 1.0,
) -> tuple[bytes, str, bool]:
    """返回 (audio_bytes, content_type, cache_hit)。"""
    _require_configured()
    content = text.strip()
    if not content:
        raise VolcTtsError("合成文本不能为空")
    if len(content) > 500:
        raise VolcTtsError("合成文本过长（上限 500 字符）")

    resolved_lang = resolve_language_code(language_code=language_code, accent=accent)
    resolved_voice = resolve_voice_id(
        voice_id=voice_id,
        gender=gender,
        accent=accent,
        language_code=resolved_lang,
    )
    model_id = settings.volc_tts_model_id or "doubao-seed-tts-3.0"
    speed = max(0.5, min(2.0, float(speed or 1.0)))

    key = _cache_key(
        text=content,
        voice_id=resolved_voice,
        language_code=resolved_lang,
        model_id=model_id,
        speed=speed,
    )
    cached = _read_cache(key)
    if cached is not None:
        logger.debug("tts cache hit key=%s", key[:12])
        return cached, "audio/mpeg", True

    url = (
        f"{settings.volc_tts_base_url.rstrip('/')}"
        f"/api/v3/text-to-speech/{quote(resolved_voice, safe='')}/streaming"
    )
    headers = {
        "X-Api-Key": settings.volc_speech_api_key,
        "Content-Type": "application/json",
        "X-Request-Id": str(uuid.uuid4()),
    }
    body = {
        "text": content,
        "model_id": model_id,
        "language_code": resolved_lang,
        "output_format": {
            "format": "mp3",
            "sample_rate": 24000,
            "bit_rate": 64000,
        },
        "voice_settings": {
            "speed": speed,
            "volume": 1.0,
        },
    }

    chunks: list[bytes] = []
    text_body = ""
    async with httpx.AsyncClient(timeout=60.0) as client:
        async with client.stream("POST", url, headers=headers, json=body) as resp:
            raw = bytearray()
            async for part in resp.aiter_bytes():
                raw.extend(part)

            text_body = raw.decode("utf-8", errors="replace")
            if resp.status_code >= 400:
                msg = f"TTS 调用失败（HTTP {resp.status_code}）"
                try:
                    err_event = json.loads(text_body.splitlines()[0])
                    err = err_event.get("error") or {}
                    if err.get("message"):
                        msg = str(err["message"])
                except Exception:  # noqa: BLE001
                    pass
                raise VolcTtsError(msg, detail=text_body[:800])

    # JSONL：按行解析 audio 事件
    for line in text_body.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            logger.warning("tts skip non-json line: %s", line[:120])
            continue

        kind = event.get("event")
        if kind == "audio":
            b64 = event.get("audio") or ""
            if b64:
                chunks.append(base64.b64decode(b64))
        elif kind == "error":
            err = event.get("error") or {}
            raise VolcTtsError(
                err.get("message") or err.get("code") or "TTS 合成失败",
                detail=event,
            )

    if not chunks:
        raise VolcTtsError("TTS 未返回音频数据", detail=text_body[:500])

    audio = b"".join(chunks)
    _write_cache(key, audio)
    logger.debug("tts cache miss key=%s bytes=%s", key[:12], len(audio))
    return audio, "audio/mpeg", False
