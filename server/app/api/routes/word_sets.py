from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import require_admin, require_teacher
from app.db.cascade import delete_cascade
from app.db.models import TeacherWordEntry, TeacherWordSet, User, UserRole
from app.db.session import get_db
from app.schemas.word_sets import (
    TeacherWordSetCreate,
    TeacherWordSetEntriesReplace,
    TeacherWordSetOut,
    TeacherWordSetUpdate,
)
from app.schemas.words import WordEntryOut

router = APIRouter(prefix="/teacher/word-sets", tags=["teacher-word-sets"])
admin_router = APIRouter(prefix="/admin/word-sets", tags=["admin-word-sets"])


async def _set_out(db: AsyncSession, row: TeacherWordSet) -> TeacherWordSetOut:
    entries = list(
        (
            await db.execute(
                select(TeacherWordEntry)
                .where(TeacherWordEntry.word_set_id == row.id)
                .order_by(TeacherWordEntry.sort_order, TeacherWordEntry.id)
            )
        ).scalars().all()
    )
    return TeacherWordSetOut(
        id=row.id,
        teacher_id=row.teacher_id,
        title=row.title,
        subtitle=row.subtitle or "",
        created_at=row.created_at,
        updated_at=row.updated_at,
        entries=[WordEntryOut.model_validate(e) for e in entries],
    )


async def _get_owned_set(
    db: AsyncSession, set_id: int, teacher: User, *, admin_ok: bool = False
) -> TeacherWordSet:
    row = (await db.execute(select(TeacherWordSet).where(TeacherWordSet.id == set_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="词集不存在")
    if admin_ok and teacher.role == UserRole.admin:
        return row
    if row.teacher_id != teacher.id:
        raise HTTPException(status_code=403, detail="无权操作此词集")
    return row


@router.get("", response_model=list[TeacherWordSetOut])
async def list_word_sets(
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    stmt = select(TeacherWordSet).order_by(TeacherWordSet.id.desc())
    if teacher.role != UserRole.admin:
        stmt = stmt.where(TeacherWordSet.teacher_id == teacher.id)
    rows = list((await db.execute(stmt)).scalars().all())
    return [await _set_out(db, r) for r in rows]


@router.post("", response_model=TeacherWordSetOut, status_code=status.HTTP_201_CREATED)
async def create_word_set(
    body: TeacherWordSetCreate,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    if teacher.role == UserRole.admin:
        raise HTTPException(status_code=400, detail="请使用老师账号创建词集")
    row = TeacherWordSet(
        teacher_id=teacher.id,
        title=body.title.strip(),
        subtitle=(body.subtitle or "").strip(),
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return await _set_out(db, row)


@router.patch("/{set_id}", response_model=TeacherWordSetOut)
async def update_word_set(
    set_id: int,
    body: TeacherWordSetUpdate,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_set(db, set_id, teacher, admin_ok=True)
    if body.title is not None:
        row.title = body.title.strip()
    if body.subtitle is not None:
        row.subtitle = body.subtitle.strip()
    await db.commit()
    await db.refresh(row)
    return await _set_out(db, row)


@router.delete("/{set_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_word_set(
    set_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_set(db, set_id, teacher, admin_ok=True)
    await delete_cascade(db, TeacherWordSet.__table__, TeacherWordSet.id == row.id)
    await db.commit()


@router.put("/{set_id}/entries", response_model=TeacherWordSetOut)
async def replace_entries(
    set_id: int,
    body: TeacherWordSetEntriesReplace,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_set(db, set_id, teacher, admin_ok=True)
    await db.execute(delete(TeacherWordEntry).where(TeacherWordEntry.word_set_id == set_id))
    for i, item in enumerate(body.entries):
        db.add(
            TeacherWordEntry(
                word_set_id=set_id,
                en=item.en.strip(),
                zh=(item.zh or "").strip(),
                ipa_uk=(item.ipa_uk or "").strip(),
                ipa_us=(item.ipa_us or "").strip(),
                example_en=(item.example_en or "").strip(),
                example_zh=(item.example_zh or "").strip(),
                image_key=(item.image_key or None),
                kind=item.kind,
                sort_order=item.sort_order if item.sort_order else i,
            )
        )
    await db.commit()
    await db.refresh(row)
    return await _set_out(db, row)


@admin_router.get("", response_model=list[TeacherWordSetOut])
async def admin_list_word_sets(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list((await db.execute(select(TeacherWordSet).order_by(TeacherWordSet.id.desc()))).scalars().all())
    return [await _set_out(db, r) for r in rows]