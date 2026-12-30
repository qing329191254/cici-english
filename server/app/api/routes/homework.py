from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Literal

from fastapi import APIRouter, Depends, Form, HTTPException, Query, status
from sqlalchemy import case, false, func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.api.deps import get_current_user, require_admin, require_teacher
from app.core import oss
from app.db.cascade import delete_cascade
from app.db.models import (
    Homework,
    HomeworkProgress,
    HomeworkSpeakReviewStatus,
    HomeworkSpeakSubmission,
    HomeworkWord,
    PointsLedger,
    TeacherGroup,
    TeacherGroupMember,
    User,
    UserRole,
)
from app.db.session import get_db
from app.schemas.homework import (
    HomeworkCreate,
    HomeworkOut,
    HomeworkRecipientOut,
    HomeworkSettingsOut,
    HomeworkSettingsUpdate,
    HomeworkWordMasteryOut,
    HomeworkWordProgressIn,
    TeacherHomeworkCountsOut,
    TeacherHomeworkListOut,
    TeacherHomeworkSummaryOut,
)
from app.schemas.homework_modes import ALL_HOMEWORK_MODES, modes_or_all, normalize_modes
from app.schemas.homework_speak import (
    HomeworkSpeakSubmissionOut,
    StudentSpeakReviewOut,
    TeacherReviewOut,
    TeacherReviewSubmit,
)
from app.schemas.words import WordEntryOut
from app.services import homework_speak
from app.services.homework_mastery import (
    PROGRESS_KINDS,
    accuracy_by_homework,
    apply_word_progress,
    counts_for_accuracy,
    homework_words,
    mastery_summary,
    mastery_word_rows,
    set_speak_pass_score,
    speak_pass_score,
    speak_unpassed_count,
    waive_speak_for_student,
)
from app.services.points_rules import homework_submit_points

teacher_router = APIRouter(prefix="/teacher/homework", tags=["teacher-homework"])
student_router = APIRouter(prefix="/homework", tags=["homework"])
teacher_reviews_router = APIRouter(prefix="/teacher/reviews", tags=["teacher-reviews"])
admin_router = APIRouter(prefix="/admin/homework", tags=["admin-homework"])


@admin_router.get("/settings", response_model=HomeworkSettingsOut)
async def admin_get_homework_settings(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    return HomeworkSettingsOut(speak_pass_score=await speak_pass_score(db))


@admin_router.put("/settings", response_model=HomeworkSettingsOut)
async def admin_update_homework_settings(
    body: HomeworkSettingsUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    await set_speak_pass_score(db, body.speak_pass_score)
    await db.commit()
    return HomeworkSettingsOut(speak_pass_score=body.speak_pass_score)


_DONE_RECENT_DAYS = 30


async def _speak_stats_by_homework(
    db: AsyncSession, homework_ids: list[int]
) -> dict[int, dict[int, tuple[float, int, int]]]:
    """homework_id -> student_id -> (avg_score, recording_count, pending_count)."""
    if not homework_ids:
        return {}
    rows = list(
        (
            await db.execute(
                select(
                    HomeworkSpeakSubmission.homework_id,
                    HomeworkSpeakSubmission.student_id,
                    func.avg(HomeworkSpeakSubmission.ai_score),
                    func.count(),
                    func.coalesce(
                        func.sum(
                            case(
                                (
                                    HomeworkSpeakSubmission.status
                                    == HomeworkSpeakReviewStatus.pending,
                                    1,
                                ),
                                else_=0,
                            )
                        ),
                        0,
                    ),
                )
                .where(HomeworkSpeakSubmission.homework_id.in_(homework_ids))
                .group_by(
                    HomeworkSpeakSubmission.homework_id,
                    HomeworkSpeakSubmission.student_id,
                )
            )
        ).all()
    )
    out: dict[int, dict[int, tuple[float, int, int]]] = {}
    for hw_id, student_id, avg_score, rec_count, pending_count in rows:
        bucket = out.setdefault(int(hw_id), {})
        bucket[int(student_id)] = (
            float(avg_score or 0.0),
            int(rec_count or 0),
            int(pending_count or 0),
        )
    return out


def _avg_speak_from_stats(
    per_student: dict[int, tuple[float, int, int]] | None,
) -> float | None:
    if not per_student:
        return None
    scores = [avg for avg, count, _ in per_student.values() if count > 0]
    if not scores:
        return None
    return sum(scores) / len(scores)


def _avg_accuracy(per_student: dict[int, float] | None) -> float | None:
    if not per_student:
        return None
    return sum(per_student.values()) / len(per_student)


async def _recipients_for(
    db: AsyncSession, homework_id: int
) -> list[HomeworkRecipientOut]:
    rows = list(
        (
            await db.execute(
                select(HomeworkProgress, User)
                .join(User, User.id == HomeworkProgress.student_id)
                .where(HomeworkProgress.homework_id == homework_id)
                .order_by(User.id)
            )
        ).all()
    )
    speak_map = (
        await _speak_stats_by_homework(db, [homework_id])
    ).get(int(homework_id), {})
    accuracy_map = (await accuracy_by_homework(db, [homework_id])).get(int(homework_id), {})
    out: list[HomeworkRecipientOut] = []
    for prog, student in rows:
        speak = speak_map.get(int(student.id))
        avg_score, rec_count, pending_count = speak or (None, 0, 0)
        allowed = modes_or_all(prog.allowed_modes)
        _, mastered_count, mastery_word_count = await mastery_summary(
            db,
            homework_id=homework_id,
            student_id=int(student.id),
            allowed_modes=allowed,
        )
        speak_left = await speak_unpassed_count(
            db,
            homework_id=homework_id,
            student_id=int(student.id),
            allowed_modes=allowed,
        )
        out.append(
            HomeworkRecipientOut(
                student_id=student.id,
                username=student.username,
                nickname=(student.nickname or student.username).strip() or student.username,
                done=bool(prog.done),
                avatar_id=resolve_avatar_preset(student),
                avatar_url=signed_avatar_url(student.avatar_key),
                allowed_modes=allowed,
                speak_score=avg_score,
                accuracy=accuracy_map.get(int(student.id)),
                recording_count=int(rec_count or 0),
                pending_review_count=int(pending_count or 0),
                mastered_count=mastered_count,
                mastery_word_count=mastery_word_count,
                speak_unpassed_count=speak_left,
            )
        )
    return out


async def _homework_out(
    db: AsyncSession,
    row: Homework,
    *,
    student_id: int | None = None,
    include_recipients: bool = True,
    submit_points_delta: int = 0,
    points: int | None = None,
) -> HomeworkOut:
    words = list(
        (
            await db.execute(
                select(HomeworkWord)
                .where(HomeworkWord.homework_id == row.id)
                .order_by(HomeworkWord.sort_order, HomeworkWord.id)
            )
        ).scalars().all()
    )
    recipients: list[HomeworkRecipientOut] = []
    done: bool | None = None
    allowed_modes: list[str] = list(ALL_HOMEWORK_MODES)
    mastery_ready: bool | None = None
    mastered_count = 0
    mastery_word_count = 0
    word_mastery: list[HomeworkWordMasteryOut] = []
    prog: HomeworkProgress | None = None
    if include_recipients:
        recipients = await _recipients_for(db, row.id)
        if student_id is not None:
            match = next((r for r in recipients if r.student_id == student_id), None)
            done = bool(match.done) if match else False
            if match is not None:
                allowed_modes = list(match.allowed_modes)
    elif student_id is not None:
        prog = (
            await db.execute(
                select(HomeworkProgress).where(
                    HomeworkProgress.homework_id == row.id,
                    HomeworkProgress.student_id == student_id,
                )
            )
        ).scalar_one_or_none()
        done = bool(prog.done) if prog else False
        if prog is not None:
            allowed_modes = modes_or_all(prog.allowed_modes)
    if student_id is not None:
        mastery_ready, mastered_count, mastery_word_count = await mastery_summary(
            db,
            homework_id=row.id,
            student_id=student_id,
            allowed_modes=allowed_modes,
        )
        word_mastery = [
            HomeworkWordMasteryOut.model_validate(item)
            for item in await mastery_word_rows(
                db,
                homework_id=row.id,
                student_id=student_id,
                allowed_modes=allowed_modes,
            )
        ]
    return HomeworkOut(
        id=row.id,
        teacher_id=row.teacher_id,
        title=row.title,
        subtitle=row.subtitle or "",
        class_name=row.class_name,
        created_at=row.created_at,
        words=[WordEntryOut.model_validate(w) for w in words],
        done=done,
        recipients=recipients,
        allowed_modes=allowed_modes,
        submit_points_delta=int(submit_points_delta or 0),
        points=points,
        mastery_ready=mastery_ready,
        mastered_count=mastered_count,
        mastery_word_count=mastery_word_count,
        word_mastery=word_mastery,
        speak_pass_score=await speak_pass_score(db),
    )


async def _get_teacher_homework(db: AsyncSession, hw_id: int, teacher: User) -> Homework:
    row = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    if teacher.role != UserRole.admin and row.teacher_id != teacher.id:
        raise HTTPException(status_code=403, detail="无权操作此作业")
    return row


def _progress_agg_subq():
    return (
        select(
            HomeworkProgress.homework_id.label("homework_id"),
            func.count().label("recipient_count"),
            func.coalesce(
                func.sum(case((HomeworkProgress.done.is_(True), 1), else_=0)),
                0,
            ).label("completed_count"),
        )
        .group_by(HomeworkProgress.homework_id)
        .subquery()
    )


def _word_agg_subq():
    return (
        select(
            HomeworkWord.homework_id.label("homework_id"),
            func.count().label("word_count"),
        )
        .group_by(HomeworkWord.homework_id)
        .subquery()
    )


def _pending_agg_subq():
    return (
        select(
            HomeworkSpeakSubmission.homework_id.label("homework_id"),
            func.count().label("pending_review_count"),
        )
        .where(HomeworkSpeakSubmission.status == HomeworkSpeakReviewStatus.pending)
        .group_by(HomeworkSpeakSubmission.homework_id)
        .subquery()
    )


def _teacher_hw_scope(teacher: User):
    if teacher.role == UserRole.admin:
        return None
    return Homework.teacher_id == teacher.id


def _is_done_expr(recipient_count, completed_count):
    return (recipient_count > 0) & (completed_count >= recipient_count)


def _is_active_expr(recipient_count, completed_count):
    return (recipient_count == 0) | (completed_count < recipient_count)


async def _modes_summary_by_homework(
    db: AsyncSession, homework_ids: list[int]
) -> dict[int, list[str]]:
    """各作业收件人 allowed_modes 的并集（保持固定顺序）。"""
    if not homework_ids:
        return {}
    rows = list(
        (
            await db.execute(
                select(
                    HomeworkProgress.homework_id,
                    HomeworkProgress.allowed_modes,
                ).where(HomeworkProgress.homework_id.in_(homework_ids))
            )
        ).all()
    )
    buckets: dict[int, set[str]] = {}
    for hw_id, stored in rows:
        hid = int(hw_id)
        bucket = buckets.setdefault(hid, set())
        for key in modes_or_all(stored):
            bucket.add(key)
    return {
        hid: [m for m in ALL_HOMEWORK_MODES if m in modes]
        for hid, modes in buckets.items()
    }


async def _teacher_homework_counts(
    db: AsyncSession, teacher: User, *, cutoff: datetime
) -> TeacherHomeworkCountsOut:
    progress = _progress_agg_subq()
    recipient_count = func.coalesce(progress.c.recipient_count, 0)
    completed_count = func.coalesce(progress.c.completed_count, 0)
    is_done = _is_done_expr(recipient_count, completed_count)
    is_active = _is_active_expr(recipient_count, completed_count)

    stmt = (
        select(
            func.coalesce(func.sum(case((is_active, 1), else_=0)), 0),
            func.coalesce(
                func.sum(
                    case(
                        (is_done & (Homework.created_at >= cutoff), 1),
                        else_=0,
                    )
                ),
                0,
            ),
            func.coalesce(
                func.sum(
                    case(
                        (is_done & (Homework.created_at < cutoff), 1),
                        else_=0,
                    )
                ),
                0,
            ),
        )
        .select_from(Homework)
        .outerjoin(progress, progress.c.homework_id == Homework.id)
    )
    scope = _teacher_hw_scope(teacher)
    if scope is not None:
        stmt = stmt.where(scope)
    active, done_recent, done_older = (await db.execute(stmt)).one()

    pending_stmt = (
        select(func.count())
        .select_from(HomeworkSpeakSubmission)
        .join(Homework, Homework.id == HomeworkSpeakSubmission.homework_id)
        .where(HomeworkSpeakSubmission.status == HomeworkSpeakReviewStatus.pending)
    )
    if scope is not None:
        pending_stmt = pending_stmt.where(scope)
    pending_review = int((await db.execute(pending_stmt)).scalar_one() or 0)

    return TeacherHomeworkCountsOut(
        active=int(active or 0),
        done_recent=int(done_recent or 0),
        done_older=int(done_older or 0),
        pending_review=pending_review,
    )


@teacher_router.post("", response_model=HomeworkOut, status_code=status.HTTP_201_CREATED)
async def create_homework(
    body: HomeworkCreate,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    if teacher.role == UserRole.admin:
        raise HTTPException(status_code=400, detail="请使用老师账号布置作业")

    modes_by_student: dict[int, list[str]] = {}
    if body.recipients:
        for r in body.recipients:
            modes_by_student[int(r.student_id)] = normalize_modes(r.modes)
    elif body.student_ids:
        for sid in body.student_ids:
            modes_by_student[int(sid)] = list(ALL_HOMEWORK_MODES)

    student_ids = sorted(modes_by_student.keys())
    if not student_ids:
        raise HTTPException(status_code=400, detail="请至少选择一名学生")

    students = list(
        (
            await db.execute(
                select(User).where(
                    User.id.in_(student_ids),
                    User.role == UserRole.student,
                )
            )
        ).scalars().all()
    )
    found = {s.id for s in students}
    missing = [sid for sid in student_ids if sid not in found]
    if missing:
        raise HTTPException(status_code=400, detail=f"学生不存在: {missing[0]}")

    row = Homework(
        teacher_id=teacher.id,
        title=body.title.strip(),
        subtitle=(body.subtitle or "").strip(),
        class_name=None,
    )
    db.add(row)
    await db.flush()
    for i, w in enumerate(body.words):
        db.add(
            HomeworkWord(
                homework_id=row.id,
                en=w.en.strip(),
                zh=(w.zh or "").strip(),
                ipa_uk=(w.ipa_uk or "").strip(),
                ipa_us=(w.ipa_us or "").strip(),
                example_en=(w.example_en or "").strip(),
                example_zh=(w.example_zh or "").strip(),
                image_key=(w.image_key or None),
                kind=w.kind,
                sort_order=w.sort_order if w.sort_order else i,
            )
        )
    for sid in student_ids:
        db.add(
            HomeworkProgress(
                homework_id=row.id,
                student_id=sid,
                done=False,
                allowed_modes=modes_by_student[sid],
            )
        )
    await db.commit()
    await db.refresh(row)
    return await _homework_out(db, row)


@teacher_router.get("", response_model=TeacherHomeworkListOut)
async def list_teacher_homework(
    status_filter: Literal["active", "done"] = Query("active", alias="status"),
    older: bool = Query(False),
    limit: int = Query(20, ge=1, le=50),
    offset: int = Query(0, ge=0),
    q: str | None = Query(None, max_length=64, description="按标题/副标题搜索"),
    student_id: int | None = Query(None, description="只看布置给该学生的作业"),
    group_id: int | None = Query(None, description="只看布置给该分组成员的作业"),
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    if student_id is not None and group_id is not None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="student_id 与 group_id 不能同时使用",
        )

    cutoff = datetime.now(timezone.utc) - timedelta(days=_DONE_RECENT_DAYS)
    counts = await _teacher_homework_counts(db, teacher, cutoff=cutoff)

    progress = _progress_agg_subq()
    words = _word_agg_subq()
    pending = _pending_agg_subq()
    recipient_count = func.coalesce(progress.c.recipient_count, 0)
    completed_count = func.coalesce(progress.c.completed_count, 0)
    word_count = func.coalesce(words.c.word_count, 0)
    pending_review_count = func.coalesce(pending.c.pending_review_count, 0)

    base = (
        select(
            Homework.id,
            Homework.teacher_id,
            Homework.title,
            Homework.subtitle,
            Homework.class_name,
            Homework.created_at,
            word_count.label("word_count"),
            recipient_count.label("recipient_count"),
            completed_count.label("completed_count"),
            pending_review_count.label("pending_review_count"),
        )
        .select_from(Homework)
        .outerjoin(progress, progress.c.homework_id == Homework.id)
        .outerjoin(words, words.c.homework_id == Homework.id)
        .outerjoin(pending, pending.c.homework_id == Homework.id)
    )
    scope = _teacher_hw_scope(teacher)
    if scope is not None:
        base = base.where(scope)

    q_norm = (q or "").strip()
    if q_norm:
        like = f"%{q_norm}%"
        base = base.where(
            or_(Homework.title.like(like), Homework.subtitle.like(like))
        )

    if student_id is not None:
        base = base.where(
            Homework.id.in_(
                select(HomeworkProgress.homework_id).where(
                    HomeworkProgress.student_id == int(student_id)
                )
            )
        )

    if group_id is not None:
        owned = await db.scalar(
            select(TeacherGroup.id).where(
                TeacherGroup.id == int(group_id),
                TeacherGroup.teacher_id == teacher.id,
            )
        )
        if owned is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="分组不存在",
            )
        base = base.where(
            Homework.id.in_(
                select(HomeworkProgress.homework_id)
                .join(
                    TeacherGroupMember,
                    TeacherGroupMember.student_id == HomeworkProgress.student_id,
                )
                .where(TeacherGroupMember.group_id == int(group_id))
            )
        )

    if status_filter == "active":
        base = base.where(_is_active_expr(recipient_count, completed_count))
    else:
        base = base.where(_is_done_expr(recipient_count, completed_count))
        if older:
            base = base.where(Homework.created_at < cutoff)
        else:
            base = base.where(Homework.created_at >= cutoff)

    total_stmt = select(func.count()).select_from(base.order_by(None).subquery())
    total = int((await db.execute(total_stmt)).scalar_one() or 0)

    page_stmt = base.order_by(Homework.id.desc()).offset(offset).limit(limit)
    rows = list((await db.execute(page_stmt)).all())
    hw_ids = [int(r.id) for r in rows]
    modes_map = await _modes_summary_by_homework(db, hw_ids)
    speak_stats = await _speak_stats_by_homework(db, hw_ids)
    accuracy_stats = await accuracy_by_homework(db, hw_ids)
    items = [
        TeacherHomeworkSummaryOut(
            id=int(r.id),
            teacher_id=int(r.teacher_id),
            title=r.title,
            subtitle=r.subtitle or "",
            class_name=r.class_name,
            created_at=r.created_at,
            word_count=int(r.word_count or 0),
            recipient_count=int(r.recipient_count or 0),
            completed_count=int(r.completed_count or 0),
            pending_review_count=int(r.pending_review_count or 0),
            avg_speak_score=_avg_speak_from_stats(speak_stats.get(int(r.id))),
            avg_accuracy=_avg_accuracy(accuracy_stats.get(int(r.id))),
            modes_summary=modes_map.get(int(r.id), list(ALL_HOMEWORK_MODES)),
        )
        for r in rows
    ]
    return TeacherHomeworkListOut(
        items=items,
        total=total,
        has_more=(offset + len(items)) < total,
        counts=counts,
    )


@teacher_router.get("/{hw_id}", response_model=HomeworkOut)
async def get_teacher_homework(
    hw_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_teacher_homework(db, hw_id, teacher)
    return await _homework_out(db, row, include_recipients=True)


@teacher_router.post("/{hw_id}/students/{student_id}/speak-waive", response_model=HomeworkOut)
async def waive_student_speak(
    hw_id: int,
    student_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_teacher_homework(db, hw_id, teacher)
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == hw_id,
                HomeworkProgress.student_id == student_id,
            )
        )
    ).scalar_one_or_none()
    if prog is None:
        raise HTTPException(status_code=404, detail="该学生不在这份作业里")
    if "speak" not in modes_or_all(prog.allowed_modes):
        raise HTTPException(status_code=400, detail="这份作业没有开放跟读")
    await waive_speak_for_student(db, homework_id=hw_id, student_id=student_id)
    await db.commit()
    return await _homework_out(db, row, include_recipients=True)


@teacher_router.delete("/{hw_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_homework(
    hw_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_teacher_homework(db, hw_id, teacher)
    await delete_cascade(db, Homework.__table__, Homework.id == row.id)
    await db.commit()


@student_router.get("", response_model=list[HomeworkOut])
async def list_student_homework(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可查看作业列表")
    hw_ids = list(
        (
            await db.execute(
                select(HomeworkProgress.homework_id).where(
                    HomeworkProgress.student_id == user.id
                )
            )
        ).scalars().all()
    )
    if not hw_ids:
        return []
    rows = list(
        (
            await db.execute(
                select(Homework)
                .where(Homework.id.in_(hw_ids))
                .order_by(Homework.id.desc())
            )
        ).scalars().all()
    )
    # 学生列表不需要全班收件人，避免作业一多就卡
    return [
        await _homework_out(db, r, student_id=user.id, include_recipients=False)
        for r in rows
    ]


@student_router.post("/{hw_id}/complete", response_model=HomeworkOut)
async def complete_homework(
    hw_id: int,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可完成作业")
    row = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == hw_id,
                HomeworkProgress.student_id == user.id,
            )
        )
    ).scalar_one_or_none()
    if prog is None:
        raise HTTPException(status_code=403, detail="该作业未布置给你")
    ready, mastered, total = await mastery_summary(
        db,
        homework_id=hw_id,
        student_id=user.id,
        allowed_modes=prog.allowed_modes,
    )
    if not ready:
        raise HTTPException(
            status_code=400,
            detail=f"还有单词未过关（{mastered}/{total}），请先完成作业练习",
        )
    now = datetime.now(timezone.utc)
    awarded = 0
    award_result = await db.execute(
        update(HomeworkProgress)
        .where(
            HomeworkProgress.id == prog.id,
            HomeworkProgress.submit_points_awarded.is_(False),
        )
        .values(
            done=True,
            completed_at=now,
            submit_points_awarded=True,
        )
    )
    if award_result.rowcount == 1:
        awarded = await homework_submit_points(db)
        if awarded > 0:
            await db.execute(
                update(User)
                .where(User.id == user.id)
                .values(points=User.points + awarded)
            )
            db.add(
                PointsLedger(
                    user_id=user.id,
                    delta=awarded,
                    title=f"交作业 · {row.title}",
                    actor_user_id=None,
                )
            )
    else:
        prog.done = True
        prog.completed_at = now

    await db.commit()
    await db.refresh(user)
    return await _homework_out(
        db,
        row,
        student_id=user.id,
        include_recipients=False,
        submit_points_delta=awarded,
        points=int(user.points or 0),
    )


@student_router.post("/{hw_id}/uncomplete", response_model=HomeworkOut)
async def uncomplete_homework(
    hw_id: int,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可撤回完成状态")
    row = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == hw_id,
                HomeworkProgress.student_id == user.id,
            )
        )
    ).scalar_one_or_none()
    if prog is None:
        raise HTTPException(status_code=403, detail="该作业未布置给你")
    prog.done = False
    prog.completed_at = None
    await db.commit()
    return await _homework_out(
        db, row, student_id=user.id, include_recipients=False
    )


@student_router.post("/{hw_id}/word-progress", response_model=HomeworkOut)
async def report_homework_word_progress(
    hw_id: int,
    body: HomeworkWordProgressIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可提交作业练习结果")
    row = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    prog = await _student_assigned(db, hw_id, user.id)
    kind = (body.kind or "").strip()
    if kind not in PROGRESS_KINDS:
        raise HTTPException(status_code=400, detail="不支持的练习类型")
    if kind == "speak":
        raise HTTPException(status_code=400, detail="跟读分数以服务端评测为准")
    allowed = set(modes_or_all(prog.allowed_modes))
    if kind not in allowed:
        raise HTTPException(status_code=400, detail="老师未开放这项练习")
    word = body.word.strip()
    words = await homework_words(db, hw_id)
    entry = next((item for item in words if item.en == word), None)
    if entry is None:
        raise HTTPException(status_code=400, detail="单词不在这份作业里")
    try:
        await apply_word_progress(
            db,
            homework_id=hw_id,
            student_id=user.id,
            word=word,
            kind=kind,
            correct=body.correct,
            score=body.score,
            track_accuracy=counts_for_accuracy(entry, kind, prog.allowed_modes),
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    await db.commit()
    return await _homework_out(db, row, student_id=user.id, include_recipients=False)


async def _student_assigned(db: AsyncSession, hw_id: int, student_id: int) -> HomeworkProgress:
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == hw_id,
                HomeworkProgress.student_id == student_id,
            )
        )
    ).scalar_one_or_none()
    if prog is None:
        raise HTTPException(status_code=403, detail="该作业未布置给你")
    return prog


@student_router.post(
    "/{hw_id}/speak-submissions",
    response_model=HomeworkSpeakSubmissionOut,
    status_code=status.HTTP_201_CREATED,
)
async def submit_homework_speak(
    hw_id: int,
    word: str = Form(...),
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """兼容旧版 App：录音和分数已在评测时保存，这里只返回那条记录。"""
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可提交跟读录音")
    hw = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if hw is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    await _student_assigned(db, hw_id, user.id)
    text = word.strip()
    if not text:
        raise HTTPException(status_code=400, detail="单词不能为空")
    row = await homework_speak.find_submission(db, homework_id=hw_id, student_id=user.id, word=text)
    if row is None:
        raise HTTPException(status_code=409, detail="没有找到这次跟读的评测录音")
    return HomeworkSpeakSubmissionOut.model_validate(row)


@student_router.get("/{hw_id}/speak-reviews", response_model=list[StudentSpeakReviewOut])
async def list_student_speak_reviews(
    hw_id: int,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    """学生查看老师给自己这份作业写的点评。"""
    if user.role != UserRole.student:
        raise HTTPException(status_code=403, detail="仅学生可查看老师点评")
    hw = (await db.execute(select(Homework).where(Homework.id == hw_id))).scalar_one_or_none()
    if hw is None:
        raise HTTPException(status_code=404, detail="作业不存在")
    await _student_assigned(db, hw_id, user.id)
    rows = (
        await db.execute(
            select(HomeworkSpeakSubmission)
            .where(
                HomeworkSpeakSubmission.homework_id == hw_id,
                HomeworkSpeakSubmission.student_id == user.id,
                HomeworkSpeakSubmission.status == HomeworkSpeakReviewStatus.done,
            )
            .order_by(HomeworkSpeakSubmission.reviewed_at.desc(), HomeworkSpeakSubmission.id.desc())
        )
    ).scalars().all()
    return [
        StudentSpeakReviewOut(
            id=row.id,
            word=row.word,
            word_zh=row.word_zh or "",
            ai_score=int(round(row.ai_score)),
            comment=comment,
            reviewed_at=row.reviewed_at,
        )
        for row in rows
        if (comment := (row.comment or "").strip())
    ]


def _sign_audio(audio_key: str | None) -> str | None:
    if not audio_key or not oss.is_configured():
        return None
    try:
        return oss.sign_url(audio_key, expires=3600)
    except Exception:
        return None


async def _review_out(
    db: AsyncSession,
    row: HomeworkSpeakSubmission,
    *,
    homework: Homework,
    student: User,
    word_count: int,
    spoken_count: int,
    homework_completed: bool,
    pass_score: int | None = None,
) -> TeacherReviewOut:
    nick = (student.nickname or student.username).strip() or student.username
    if pass_score is None:
        pass_score = await speak_pass_score(db)
    return TeacherReviewOut(
        id=row.id,
        batch_id=f"hw_{homework.id}",
        batch_title=homework.title,
        student_id=student.id,
        student_name=nick,
        student_avatar_id=resolve_avatar_preset(student),
        student_avatar_url=signed_avatar_url(student.avatar_key),
        word=row.word,
        word_zh=row.word_zh or "",
        ai_score=int(round(row.ai_score)),
        speak_pass_score=pass_score,
        speak_passed=float(row.ai_score) >= pass_score,
        audio_url=_sign_audio(row.audio_key),
        recording_version=homework_speak.recording_version(row.audio_key),
        submitted_at=row.created_at,
        status=row.status.value if hasattr(row.status, "value") else str(row.status),
        homework_word_count=word_count,
        spoken_count=spoken_count,
        homework_completed=homework_completed,
        comment=(row.comment or None),
        points_delta=row.points_delta,
        reviewed_at=row.reviewed_at,
    )


@teacher_reviews_router.get("", response_model=list[TeacherReviewOut])
async def list_teacher_reviews(
    homework_id: int | None = None,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    stmt = (
        select(HomeworkSpeakSubmission, Homework, User)
        .join(Homework, Homework.id == HomeworkSpeakSubmission.homework_id)
        .join(User, User.id == HomeworkSpeakSubmission.student_id)
        .order_by(HomeworkSpeakSubmission.id.desc())
    )
    if teacher.role != UserRole.admin:
        stmt = stmt.where(Homework.teacher_id == teacher.id)
    if homework_id is not None:
        stmt = stmt.where(HomeworkSpeakSubmission.homework_id == homework_id)

    rows = list((await db.execute(stmt)).all())
    if not rows:
        return []

    hw_ids = {hw.id for _, hw, _ in rows}
    word_counts = dict(
        (
            await db.execute(
                select(HomeworkWord.homework_id, func.count())
                .where(HomeworkWord.homework_id.in_(hw_ids))
                .group_by(HomeworkWord.homework_id)
            )
        ).all()
    )
    spoken_counts = {
        (hw_id, student_id): int(cnt)
        for hw_id, student_id, cnt in (
            await db.execute(
                select(
                    HomeworkSpeakSubmission.homework_id,
                    HomeworkSpeakSubmission.student_id,
                    func.count(),
                )
                .where(HomeworkSpeakSubmission.homework_id.in_(hw_ids))
                .group_by(
                    HomeworkSpeakSubmission.homework_id,
                    HomeworkSpeakSubmission.student_id,
                )
            )
        ).all()
    }
    progress_rows = list(
        (
            await db.execute(
                select(HomeworkProgress).where(HomeworkProgress.homework_id.in_(hw_ids))
            )
        ).scalars().all()
    )
    done_map = {(p.homework_id, p.student_id): bool(p.done) for p in progress_rows}

    out: list[TeacherReviewOut] = []
    pass_score = await speak_pass_score(db)
    for sub, hw, student in rows:
        out.append(
            await _review_out(
                db,
                sub,
                homework=hw,
                student=student,
                word_count=int(word_counts.get(hw.id, 0)),
                spoken_count=spoken_counts.get((hw.id, student.id), 0),
                homework_completed=done_map.get((hw.id, student.id), False),
                pass_score=pass_score,
            )
        )
    return out


async def _load_review_bundle(
    db: AsyncSession, review_id: int, teacher: User
) -> tuple[HomeworkSpeakSubmission, Homework, User]:
    row = (
        await db.execute(
            select(HomeworkSpeakSubmission, Homework, User)
            .join(Homework, Homework.id == HomeworkSpeakSubmission.homework_id)
            .join(User, User.id == HomeworkSpeakSubmission.student_id)
            .where(HomeworkSpeakSubmission.id == review_id)
        )
    ).one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="录音不存在")
    sub, hw, student = row
    if teacher.role != UserRole.admin and hw.teacher_id != teacher.id:
        raise HTTPException(status_code=403, detail="无权查看")
    return sub, hw, student


async def _build_review_out(
    db: AsyncSession,
    *,
    sub: HomeworkSpeakSubmission,
    hw: Homework,
    student: User,
) -> TeacherReviewOut:
    word_count = (
        await db.execute(
            select(func.count()).select_from(HomeworkWord).where(HomeworkWord.homework_id == hw.id)
        )
    ).scalar_one()
    spoken_count = (
        await db.execute(
            select(func.count())
            .select_from(HomeworkSpeakSubmission)
            .where(
                HomeworkSpeakSubmission.homework_id == hw.id,
                HomeworkSpeakSubmission.student_id == student.id,
            )
        )
    ).scalar_one()
    prog = (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == hw.id,
                HomeworkProgress.student_id == student.id,
            )
        )
    ).scalar_one_or_none()
    return await _review_out(
        db,
        sub,
        homework=hw,
        student=student,
        word_count=int(word_count or 0),
        spoken_count=int(spoken_count or 0),
        homework_completed=bool(prog.done) if prog else False,
    )


@teacher_reviews_router.get("/{review_id}", response_model=TeacherReviewOut)
async def get_teacher_review(
    review_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    sub, hw, student = await _load_review_bundle(db, review_id, teacher)
    return await _build_review_out(db, sub=sub, hw=hw, student=student)


@teacher_reviews_router.post("/{review_id}", response_model=TeacherReviewOut)
async def submit_teacher_review(
    review_id: int,
    body: TeacherReviewSubmit,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    sub, hw, student = await _load_review_bundle(db, review_id, teacher)

    delta = int(body.points_delta or 0)
    word, student_id, teacher_id = sub.word, student.id, teacher.id
    sub_id, audio_key, version = sub.id, sub.audio_key, body.recording_version
    # 只有仍待点评的录音能结算，重复或并发提交只成功一次。
    conditions = [
        HomeworkSpeakSubmission.id == sub_id,
        HomeworkSpeakSubmission.status == HomeworkSpeakReviewStatus.pending,
    ]
    if version is not None:
        # 点评只能落在老师看到的那次录音上。
        if version == homework_speak.recording_version(audio_key):
            conditions.append(HomeworkSpeakSubmission.audio_key == audio_key)
        else:
            conditions.append(false())
    claimed = await db.execute(
        update(HomeworkSpeakSubmission)
        .where(*conditions)
        .values(
            comment=(body.comment or "").strip(),
            points_delta=delta,
            status=HomeworkSpeakReviewStatus.done,
            reviewed_at=datetime.now(timezone.utc),
        )
    )
    if claimed.rowcount != 1:
        await db.rollback()
        if version is not None:
            latest = (
                await db.execute(
                    select(HomeworkSpeakSubmission.audio_key, HomeworkSpeakSubmission.status).where(
                        HomeworkSpeakSubmission.id == sub_id
                    )
                )
            ).one_or_none()
            if (
                latest is not None
                and latest.status == HomeworkSpeakReviewStatus.pending
                and homework_speak.recording_version(latest.audio_key) != version
            ):
                raise HTTPException(status_code=409, detail="学生已重新录音，请刷新后再点评")
        raise HTTPException(status_code=409, detail="这条录音已经点评过了")
    if delta != 0:
        changed = await db.execute(
            update(User)
            .where(User.id == student_id, User.points + delta >= 0)
            .values(points=User.points + delta)
        )
        if changed.rowcount != 1:
            await db.rollback()
            raise HTTPException(status_code=400, detail="学生积分不足，无法扣减")
        db.add(
            PointsLedger(
                user_id=student_id,
                delta=delta,
                title=f"作业跟读点评 · {word}",
                actor_user_id=teacher_id,
            )
        )

    await db.commit()
    await db.refresh(sub)
    await db.refresh(student)
    return await _build_review_out(db, sub=sub, hw=hw, student=student)
