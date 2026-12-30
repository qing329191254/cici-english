"""根据评测引擎的 tipId 和录音本身的音量，判断这次录音要不要重录。"""

from __future__ import annotations

import io
import math
import sys
import wave
from array import array
from typing import Any

NO_SOUND = "没听到声音，请再读一次"
TOO_QUIET = "声音太小，请靠近麦克风再读一次"
TOO_LOUD = "声音太大，请离麦克风远一点再读一次"
TOO_NOISY = "周围有点吵，请换个安静的地方再读一次"

# 最响 100ms 的 RMS（dBFS）。引擎在读错内容时也可能报音量低，所以再用录音本身核对。
_QUIET_DBFS = -30.0
_SILENT_DBFS = -50.0


def loudest_dbfs(audio: bytes) -> float | None:
    try:
        with wave.open(io.BytesIO(audio)) as wf:
            if wf.getsampwidth() != 2:
                return None
            rate, channels = wf.getframerate(), wf.getnchannels()
            pcm = wf.readframes(wf.getnframes())
    except (wave.Error, EOFError, ValueError):
        return None
    samples = array("h")
    samples.frombytes(pcm[: len(pcm) // 2 * 2])
    if sys.byteorder == "big":
        samples.byteswap()
    if not samples:
        return -120.0
    step = max(1, rate // 10) * channels
    loudest = 0.0
    for i in range(0, len(samples), step):
        chunk = samples[i : i + step : 3]
        loudest = max(loudest, sum(s * s for s in chunk) / len(chunk))
    if loudest <= 0:
        return -120.0
    return 10 * math.log10(loudest / (32768.0**2))


def _tip_id(raw: Any) -> int:
    result = raw.get("result") if isinstance(raw, dict) else None
    info = result.get("info") if isinstance(result, dict) else None
    if not isinstance(info, dict):
        return 0
    try:
        return int(info.get("tipId") or 0)
    except (TypeError, ValueError):
        return 0


def quality_issue(raw: Any, audio: bytes, *, overall: int, pass_score: int) -> str | None:
    """返回重录提示；录音可用或分数已经过关时返回 None。"""
    if overall >= pass_score:
        return None
    tip = _tip_id(raw)
    if tip == 10006:
        return TOO_NOISY
    if tip in (10005, 10008):
        return TOO_LOUD
    if tip in (10000, 10002, 10003):
        return NO_SOUND
    if tip != 10004 and overall > 0:
        return None
    level = loudest_dbfs(audio)
    if level is None:
        return TOO_QUIET if tip == 10004 else None
    if level <= _SILENT_DBFS:
        return NO_SOUND
    if level <= _QUIET_DBFS:
        return TOO_QUIET
    return None
