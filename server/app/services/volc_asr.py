"""豆包流式语音识别 2.0：上传整段音频，经 WebSocket nostream 转写。"""

from __future__ import annotations

import gzip
import json
import logging
import struct
import uuid
from typing import Any

import websockets
from websockets.exceptions import WebSocketException

from app.core.config import settings

logger = logging.getLogger(__name__)

WS_URL = "wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_nostream"

PROTOCOL_VERSION = 0b0001
HEADER_SIZE = 0b0001
FULL_CLIENT = 0b0001
AUDIO_ONLY = 0b0010
FULL_SERVER = 0b1001
ERROR_RESP = 0b1111
JSON_SERIAL = 0b0001
NO_SERIAL = 0b0000
GZIP = 0b0001


class VolcAsrNotConfiguredError(RuntimeError):
    pass


class VolcAsrError(RuntimeError):
    def __init__(self, message: str, *, detail: object = None):
        super().__init__(message)
        self.detail = detail


def is_configured() -> bool:
    return bool(settings.volc_speech_api_key and settings.volc_asr_resource_id)


def _require_configured() -> None:
    if not is_configured():
        raise VolcAsrNotConfiguredError(
            "ASR 未配置：请在 server/.env 填写 VOLC_SPEECH_API_KEY / VOLC_ASR_RESOURCE_ID"
        )


def _header(msg_type: int, flags: int, serial: int, comp: int) -> bytes:
    return bytes(
        [
            (PROTOCOL_VERSION << 4) | HEADER_SIZE,
            (msg_type << 4) | flags,
            (serial << 4) | comp,
            0x00,
        ]
    )


def _build_full_client(params: dict[str, Any]) -> bytes:
    body = gzip.compress(json.dumps(params, ensure_ascii=False).encode("utf-8"))
    return _header(FULL_CLIENT, 0b0001, JSON_SERIAL, GZIP) + struct.pack(">i", 1) + struct.pack(
        ">I", len(body)
    ) + body


def _build_audio(chunk: bytes, seq: int, *, last: bool) -> bytes:
    body = gzip.compress(chunk)
    if last:
        flags = 0b0011
        seq = -abs(seq)
    else:
        flags = 0b0001
    return _header(AUDIO_ONLY, flags, NO_SERIAL, GZIP) + struct.pack(">i", seq) + struct.pack(
        ">I", len(body)
    ) + body


def _parse_response(data: bytes) -> tuple[str, dict[str, Any] | str]:
    if len(data) < 4:
        return "OTHER", {}
    header_size = (data[0] & 0x0F) * 4
    msg_type = data[1] >> 4
    flags = data[1] & 0x0F
    comp = data[2] & 0x0F
    rest = data[header_size:]

    if msg_type == ERROR_RESP:
        if len(rest) < 8:
            return "ERROR", "ASR 错误响应过短"
        code = struct.unpack(">I", rest[:4])[0]
        size = struct.unpack(">I", rest[4:8])[0]
        msg = rest[8 : 8 + size]
        if comp == GZIP and msg:
            try:
                msg = gzip.decompress(msg)
            except OSError:
                pass
        return "ERROR", f"{code}: {msg.decode('utf-8', 'replace')}"

    if msg_type == FULL_SERVER:
        if flags & 0b0001 and len(rest) >= 4:
            rest = rest[4:]
        if len(rest) < 4:
            return "SERVER", {}
        size = struct.unpack(">I", rest[:4])[0]
        body = rest[4 : 4 + size]
        if comp == GZIP and body:
            body = gzip.decompress(body)
        obj = json.loads(body.decode("utf-8")) if body else {}
        return "SERVER", obj

    return "OTHER", {}


def _extract_text(payload: dict[str, Any]) -> str:
    result = payload.get("result")
    if isinstance(result, dict):
        text = result.get("text")
        if isinstance(text, str) and text.strip():
            return text.strip()
        utterances = result.get("utterances")
        if isinstance(utterances, list):
            parts = [
                u.get("text", "").strip()
                for u in utterances
                if isinstance(u, dict) and u.get("text")
            ]
            joined = "".join(parts).strip()
            if joined:
                return joined
    if isinstance(result, list):
        parts = []
        for item in result:
            if isinstance(item, dict) and item.get("text"):
                parts.append(str(item["text"]).strip())
        joined = "".join(parts).strip()
        if joined:
            return joined
    text = payload.get("text")
    if isinstance(text, str):
        return text.strip()
    return ""


def _strip_wav_header(audio: bytes) -> tuple[bytes, str]:
    """若是标准 WAV 则去掉头，按 pcm 发送；否则原样按 wav 发送。"""
    if len(audio) > 44 and audio[:4] == b"RIFF" and audio[8:12] == b"WAVE":
        # 找 data chunk
        offset = 12
        while offset + 8 <= len(audio):
            chunk_id = audio[offset : offset + 4]
            chunk_size = struct.unpack("<I", audio[offset + 4 : offset + 8])[0]
            offset += 8
            if chunk_id == b"data":
                return audio[offset : offset + chunk_size], "pcm"
            offset += chunk_size
        return audio[44:], "pcm"
    return audio, "wav"


async def recognize_audio(
    *,
    audio_bytes: bytes,
    language: str = "en-US",
    user_id: str = "cici",
) -> str:
    _require_configured()
    if not audio_bytes:
        raise VolcAsrError("音频内容为空")
    if len(audio_bytes) > 8 * 1024 * 1024:
        raise VolcAsrError("音频过大（上限 8MB）")

    pcm_or_wav, fmt = _strip_wav_header(audio_bytes)
    if not pcm_or_wav:
        raise VolcAsrError("音频数据无效")

    lang = (language or "en-US").strip() or "en-US"
    params: dict[str, Any] = {
        "user": {"uid": str(user_id)},
        "audio": {
            "format": "pcm" if fmt == "pcm" else "wav",
            "codec": "raw",
            "rate": 16000,
            "bits": 16,
            "channel": 1,
            "language": lang,
        },
        "request": {
            "model_name": "bigmodel",
            "enable_itn": True,
            "enable_punc": True,
            "enable_ddc": True,
            "show_utterances": True,
            "result_type": "full",
        },
    }

    headers = {
        "X-Api-Key": settings.volc_speech_api_key,
        "X-Api-Resource-Id": settings.volc_asr_resource_id,
        "X-Api-Request-Id": str(uuid.uuid4()),
        "X-Api-Connect-Id": str(uuid.uuid4()),
        "X-Api-Sequence": "-1",
    }

    # 200ms @ 16k/16bit/mono = 6400 bytes
    chunk_size = 6400
    final_text = ""

    try:
        async with websockets.connect(
            WS_URL,
            additional_headers=headers,
            max_size=None,
            open_timeout=20,
            close_timeout=5,
        ) as ws:
            await ws.send(_build_full_client(params))
            first = await ws.recv()
            if isinstance(first, bytes):
                kind, payload = _parse_response(first)
                if kind == "ERROR":
                    raise VolcAsrError(str(payload))

            seq = 2
            total = len(pcm_or_wav)
            if total == 0:
                raise VolcAsrError("音频数据为空")

            offset = 0
            while offset < total:
                end = min(offset + chunk_size, total)
                chunk = pcm_or_wav[offset:end]
                offset = end
                last = offset >= total
                await ws.send(_build_audio(chunk, seq, last=last))
                try:
                    resp = await ws.recv()
                except WebSocketException as exc:
                    raise VolcAsrError(f"ASR 连接中断：{exc}") from exc
                if isinstance(resp, bytes):
                    kind, payload = _parse_response(resp)
                    if kind == "ERROR":
                        raise VolcAsrError(str(payload))
                    if kind == "SERVER" and isinstance(payload, dict):
                        text = _extract_text(payload)
                        if text:
                            final_text = text
                        # 部分实现用负 sequence / last 包结束
                        if last and (payload.get("code") not in (None, 0, "0")):
                            code = payload.get("code")
                            if code not in (0, "0", None, 1000):
                                msg = payload.get("message") or payload.get("msg") or str(payload)
                                # 仍可能带部分结果
                                if not final_text:
                                    raise VolcAsrError(f"ASR 失败：{msg}", detail=payload)
                seq += 1

    except VolcAsrError:
        raise
    except WebSocketException as exc:
        raise VolcAsrError(f"ASR WebSocket 失败：{exc}") from exc
    except Exception as exc:  # noqa: BLE001
        logger.exception("volc asr failed")
        raise VolcAsrError(f"ASR 调用失败：{exc}") from exc

    if not final_text:
        raise VolcAsrError("未识别到有效文本，请再说一次")
    return final_text
