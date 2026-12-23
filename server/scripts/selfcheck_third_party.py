"""部署后第三方自检：用服务器上的生产配置，对每个云服务发一条最小真实请求。

在 server 目录下用虚拟环境执行（读 server/.env）：
    .venv/bin/python scripts/selfcheck_third_party.py

已配置但调用失败 → 退出码 1；未配置只打印「未配置」，不算失败。
不登录任何用户账号，不写业务数据；OSS 只写一个自检对象并当场删除。
"""

from __future__ import annotations

import asyncio
import struct
import sys
import uuid
from collections.abc import Awaitable, Callable
from pathlib import Path

SERVER_ROOT = Path(__file__).resolve().parents[1]
if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))

from app.core import oss  # noqa: E402
from app.core.config import settings  # noqa: E402
from app.services import oral_eval, volc_asr, volc_llm, volc_tts  # noqa: E402

_TTS_TEXT = "Cici self check"
_ASR_SILENT_REPLY = "未识别到有效文本，请再说一次"


def _silent_wav(seconds: float = 0.6, rate: int = 16000) -> bytes:
    frames = b"\x00\x00" * int(rate * seconds)
    header = b"RIFF" + struct.pack("<I", 36 + len(frames)) + b"WAVE"
    header += b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16)
    header += b"data" + struct.pack("<I", len(frames))
    return header + frames


async def _check_oss() -> str:
    key = oss.object_key("healthcheck", f"selfcheck-{uuid.uuid4().hex}.txt")
    await asyncio.to_thread(oss.upload_bytes, key, b"cici-selfcheck", "text/plain")
    try:
        if not await asyncio.to_thread(oss.object_exists, key):
            raise RuntimeError("上传后读不到自检对象")
    finally:
        await asyncio.to_thread(oss.delete_object, key)
    return "上传、读取、删除通过"


async def _check_llm() -> str:
    reply = await volc_llm.chat(
        messages=[{"role": "user", "content": "Reply with the single word OK."}],
        temperature=0,
    )
    if not reply.strip():
        raise RuntimeError("大模型返回空内容")
    return f"回复 {len(reply.strip())} 字"


async def _check_tts() -> str:
    # 本地有缓存时不会真正请求云端，先删掉这一句的缓存。
    lang = volc_tts.resolve_language_code(accent="us")
    voice = volc_tts.resolve_voice_id(accent="us", language_code=lang)
    key = volc_tts._cache_key(
        text=_TTS_TEXT,
        voice_id=voice,
        language_code=lang,
        model_id=settings.volc_tts_model_id or "doubao-seed-tts-3.0",
        speed=1.0,
    )
    volc_tts._cache_path(key).unlink(missing_ok=True)
    audio, _, cache_hit = await volc_tts.synthesize(text=_TTS_TEXT, accent="us")
    if cache_hit:
        raise RuntimeError("仍命中本地缓存，没有请求云端")
    if not audio:
        raise RuntimeError("合成音频为空")
    return f"合成 {len(audio)} 字节"


async def _check_asr() -> str:
    try:
        text = await volc_asr.recognize_audio(audio_bytes=_silent_wav(), user_id="selfcheck")
    except volc_asr.VolcAsrError as exc:
        # 静音识别不出文字是正常结果，说明连接和鉴权都已通过。
        if str(exc) == _ASR_SILENT_REPLY:
            return "连接与鉴权通过（静音无文本）"
        raise
    return f"识别到 {len(text)} 字"


async def _check_oral_eval() -> str:
    warrant_id, _ = await oral_eval.get_warrant(
        user_id=f"selfcheck-{uuid.uuid4().hex[:8]}",
        user_client_ip="127.0.0.1",
    )
    if not warrant_id:
        raise RuntimeError("没有拿到授权")
    return "授权通过"


_CHECKS: list[tuple[str, Callable[[], bool], Callable[[], Awaitable[str]]]] = [
    ("OSS 对象存储", oss.is_configured, _check_oss),
    ("大模型对话", volc_llm.is_configured, _check_llm),
    ("语音合成 TTS", volc_tts.is_configured, _check_tts),
    ("语音识别 ASR", volc_asr.is_configured, _check_asr),
    ("口语评测", oral_eval.is_configured, _check_oral_eval),
]


async def main() -> int:
    failed = 0
    for name, configured, check in _CHECKS:
        if not configured():
            print(f"[未配置] {name}")
            continue
        try:
            detail = await asyncio.wait_for(check(), timeout=40)
        except Exception as exc:  # noqa: BLE001
            failed += 1
            print(f"[失败] {name}：{type(exc).__name__}: {exc}")
            continue
        print(f"[通过] {name}：{detail}")
    if failed:
        print(f"第三方自检失败 {failed} 项")
        return 1
    print("第三方自检通过")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
