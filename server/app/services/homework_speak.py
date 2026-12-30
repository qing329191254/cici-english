"""作业跟读录音：评测时由服务端保存录音和这次的评测分，供老师回听点评。"""

from __future__ import annotations

import hashlib
import logging
import re
import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool

from app.core import oss
from app.db.models import HomeworkSpeakReviewStatus, HomeworkSpeakSubmission, HomeworkWord

logger = logging.getLogger(__name__)

MAX_AUDIO_BYTES = 8 * 1024 * 1024


def _slug_word(word: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9]+", "_", (word or "").strip())[:48].strip("_")
    return cleaned or "word"


def recording_version(audio_key: str | None) -> str:
    """录音版本：每次重录都会换 audio_key，对外只给摘要，不暴露存储路径。"""
    return hashlib.sha256((audio_key or "").encode()).hexdigest()[:16]


def storage_ready() -> bool:
    return oss.is_configured()


def store_audio(key: str, data: bytes, content_type: str) -> None:
    oss.upload_bytes(key, data, content_type=content_type)


async def find_submission(
    db: AsyncSession, *, homework_id: int, student_id: int, word: str
) -> HomeworkSpeakSubmission | None:
    return (
        await db.execute(
            select(HomeworkSpeakSubmission).where(
                HomeworkSpeakSubmission.homework_id == homework_id,
                HomeworkSpeakSubmission.student_id == student_id,
                HomeworkSpeakSubmission.word == word,
            )
        )
    ).scalar_one_or_none()


async def save_submission(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    word: str,
    score: float,
    audio: bytes,
    content_type: str = "audio/wav",
) -> str | None:
    """保存录音并提交；失败时返回原因，不影响已记下的过关分。"""
    if not storage_ready():
        return "对象存储未配置，无法保存录音"
    if not audio:
        return "录音内容为空"
    if len(audio) > MAX_AUDIO_BYTES:
        return "录音过大（上限 8MB）"
    key = oss.object_key(
        "homework", str(homework_id), str(student_id), f"{_slug_word(word)}_{uuid.uuid4().hex}.wav"
    )
    try:
        await run_in_threadpool(store_audio, key, audio, content_type)
    except Exception as exc:  # noqa: BLE001
        logger.warning("作业跟读录音上传失败: %s", exc)
        return "录音上传失败"

    zh = (
        await db.execute(
            select(HomeworkWord.zh).where(
                HomeworkWord.homework_id == homework_id, HomeworkWord.en == word
            )
        )
    ).scalars().first() or ""
    safe = max(0.0, min(100.0, float(score)))
    row = await find_submission(db, homework_id=homework_id, student_id=student_id, word=word)
    if row is None:
        db.add(
            HomeworkSpeakSubmission(
                homework_id=homework_id,
                student_id=student_id,
                word=word,
                word_zh=zh,
                audio_key=key,
                ai_score=safe,
                status=HomeworkSpeakReviewStatus.pending,
            )
        )
    else:
        row.audio_key = key
        row.ai_score = safe
        row.word_zh = zh or row.word_zh
        row.status = HomeworkSpeakReviewStatus.pending
        row.comment = ""
        row.points_delta = None
        row.reviewed_at = None
    await db.commit()
    return None
