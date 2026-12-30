from __future__ import annotations

from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql import ColumnElement

from app.api.deps import get_current_user
from app.db.models import SpeakScore, StudyEvent, User, UserWordFavorite
from app.db.session import get_db
from app.schemas.study import (
    SpeakScoreCreate,
    SpeakScoreEventOut,
    SpeakScoreOut,
    SpeechReportOut,
    StudyEventCreate,
    StudyEventOut,
    StudyEventPageOut,
    WordFavoriteCreate,
    WordFavoriteOut,
    WordFavoritePageOut,
)
from app.services.homework_mastery import speak_pass_score

_ALLOWED_SOURCE_TYPES = frozenset({"textbook", "homework", "mine", "other"})


def _normalize_word_key(en: str) -> str:
    return " ".join(en.strip().lower().split())


def _normalize_source_type(raw: str | None) -> str:
    value = (raw or "other").strip().lower()
    return value if value in _ALLOWED_SOURCE_TYPES else "other"


def _ilike_contains(column: ColumnElement[str], q: str):
    escaped = q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return column.ilike(f"%{escaped}%", escape="\\")

router = APIRouter(prefix="/study", tags=["study"])


@router.post("/events", response_model=StudyEventOut, status_code=201)
async def create_study_event(
    body: StudyEventCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    row = StudyEvent(
        user_id=user.id,
        title=body.title.strip(),
        subtitle=(body.subtitle or "").strip(),
        result=(body.result or "").strip(),
        kind=(body.kind or "").strip(),
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return StudyEventOut.model_validate(row)


@router.get("/events", response_model=StudyEventPageOut)
async def list_study_events(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=20, ge=1, le=50),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    stmt = select(StudyEvent).where(StudyEvent.user_id == user.id)
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(
            or_(
                _ilike_contains(StudyEvent.title, keyword),
                _ilike_contains(StudyEvent.subtitle, keyword),
                _ilike_contains(StudyEvent.result, keyword),
                _ilike_contains(StudyEvent.kind, keyword),
            )
        )
    rows = list(
        (
            await db.execute(
                stmt.order_by(StudyEvent.id.desc()).offset(offset).limit(limit + 1)
            )
        ).scalars().all()
    )
    has_more = len(rows) > limit
    items = rows[:limit]
    return StudyEventPageOut(
        items=[StudyEventOut.model_validate(r) for r in items],
        has_more=has_more,
        offset=offset,
        limit=limit,
    )


def _dim_avg(values: list[float]) -> float | None:
    if not values:
        return None
    return round(sum(values) / len(values), 2)


@router.post("/speak-scores", response_model=SpeakScoreOut, status_code=201)
async def create_speak_score(
    body: SpeakScoreCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    row = SpeakScore(
        user_id=user.id,
        word_set_id=body.word_set_id,
        word=body.word.strip(),
        score=body.score,
        pronunciation=body.pronunciation,
        fluency=body.fluency,
        integrity=body.integrity,
        wrong_count=body.wrong_count,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return SpeakScoreOut.model_validate(row)


@router.get("/speech-report", response_model=SpeechReportOut)
async def speech_report(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    days: int = Query(default=7, ge=1, le=90),
    word_set_id: int | None = Query(default=None),
):
    """按近 N 天汇总口语报告（维分/低分词/事件均落在同一时间窗）。低分词以跟读过关分为准。"""
    pass_score = await speak_pass_score(db)
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    stmt = select(SpeakScore).where(
        SpeakScore.user_id == user.id,
        SpeakScore.created_at >= cutoff,
    )
    if word_set_id is not None:
        stmt = stmt.where(SpeakScore.word_set_id == word_set_id)
    rows = list((await db.execute(stmt)).scalars().all())
    if not rows:
        return SpeechReportOut(
            overall_avg=0.0,
            pronunciation_avg=None,
            fluency_avg=None,
            integrity_avg=None,
            sample_count=0,
            dimension_sample_count=0,
            period_days=days,
            speak_pass_score=pass_score,
            low_score_words=[],
            wrong_words=[],
            recent_events=[],
        )
    overall_avg = round(sum(r.score for r in rows) / len(rows), 2)
    pronunciation_vals = [
        float(r.pronunciation) for r in rows if r.pronunciation is not None
    ]
    fluency_vals = [float(r.fluency) for r in rows if r.fluency is not None]
    integrity_vals = [float(r.integrity) for r in rows if r.integrity is not None]
    dim_rows = sum(
        1
        for r in rows
        if r.pronunciation is not None or r.fluency is not None or r.integrity is not None
    )
    # 旧数据只有总分：发音用综合分兜底，流利/完整保持空，避免假分。
    pronunciation_avg = _dim_avg(pronunciation_vals)
    if pronunciation_avg is None:
        pronunciation_avg = overall_avg
    low = sorted({r.word for r in rows if r.score < pass_score})
    wrong = sorted({r.word for r in rows if r.wrong_count > 0})
    recent = sorted(
        rows,
        key=lambda r: (r.created_at, r.id),
        reverse=True,
    )[:100]
    recent_events = [
        SpeakScoreEventOut(
            id=r.id,
            word=r.word,
            word_set_id=r.word_set_id,
            score=r.score,
            pronunciation=r.pronunciation,
            fluency=r.fluency,
            integrity=r.integrity,
            created_at=r.created_at,
        )
        for r in recent
    ]
    return SpeechReportOut(
        overall_avg=overall_avg,
        pronunciation_avg=pronunciation_avg,
        fluency_avg=_dim_avg(fluency_vals),
        integrity_avg=_dim_avg(integrity_vals),
        sample_count=len(rows),
        dimension_sample_count=dim_rows,
        period_days=days,
        speak_pass_score=pass_score,
        low_score_words=low,
        wrong_words=wrong,
        recent_events=recent_events,
    )


@router.get("/favorites", response_model=WordFavoritePageOut)
async def list_favorites(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    stmt = select(UserWordFavorite).where(UserWordFavorite.user_id == user.id)
    count_stmt = (
        select(func.count())
        .select_from(UserWordFavorite)
        .where(UserWordFavorite.user_id == user.id)
    )
    keyword = (q or "").strip()
    if keyword:
        filt = or_(
            _ilike_contains(UserWordFavorite.en, keyword),
            _ilike_contains(UserWordFavorite.zh, keyword),
            _ilike_contains(UserWordFavorite.source_title, keyword),
        )
        stmt = stmt.where(filt)
        count_stmt = count_stmt.where(filt)

    total = int((await db.execute(count_stmt)).scalar_one() or 0)
    rows = list(
        (
            await db.execute(
                stmt.order_by(UserWordFavorite.id.desc())
                .offset(offset)
                .limit(limit + 1)
            )
        )
        .scalars()
        .all()
    )
    has_more = len(rows) > limit
    items = rows[:limit]
    return WordFavoritePageOut(
        items=[WordFavoriteOut.model_validate(r) for r in items],
        has_more=has_more,
        offset=offset,
        limit=limit,
        total=total,
    )


@router.put("/favorites", response_model=WordFavoriteOut)
async def upsert_favorite(
    body: WordFavoriteCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    en = body.en.strip()
    word_key = _normalize_word_key(en)
    if not word_key:
        raise HTTPException(status_code=400, detail="单词不能为空")

    source_type = _normalize_source_type(body.source_type)
    source_title = (body.source_title or "").strip() or "其它"
    zh = (body.zh or "").strip()
    ipa = (body.ipa or "").strip()

    row = (
        await db.execute(
            select(UserWordFavorite).where(
                UserWordFavorite.user_id == user.id,
                UserWordFavorite.word_key == word_key,
            )
        )
    ).scalar_one_or_none()

    if row is None:
        row = UserWordFavorite(
            user_id=user.id,
            word_key=word_key,
            en=en,
            zh=zh,
            ipa=ipa,
            source_type=source_type,
            source_title=source_title,
        )
        db.add(row)
    else:
        row.en = en
        if zh:
            row.zh = zh
        if ipa:
            row.ipa = ipa
        row.source_type = source_type
        row.source_title = source_title

    await db.commit()
    await db.refresh(row)
    return WordFavoriteOut.model_validate(row)


@router.delete("/favorites/{word_key}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_favorite(
    word_key: str,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    key = _normalize_word_key(word_key)
    if not key:
        raise HTTPException(status_code=400, detail="单词不能为空")
    row = (
        await db.execute(
            select(UserWordFavorite).where(
                UserWordFavorite.user_id == user.id,
                UserWordFavorite.word_key == key,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        return None
    await db.delete(row)
    await db.commit()
    return None