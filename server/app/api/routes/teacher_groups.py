from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.api.deps import require_teacher
from app.db.cascade import delete_cascade
from app.db.models import TeacherGroup, TeacherGroupMember, User, UserRole
from app.db.session import get_db
from app.schemas.teacher_groups import (
    TeacherGroupCreate,
    TeacherGroupMemberOut,
    TeacherGroupMembersPut,
    TeacherGroupOut,
    TeacherGroupUpdate,
)

router = APIRouter(prefix="/teacher/groups", tags=["teacher-groups"])


async def _load_students_map(db: AsyncSession, student_ids: list[int]) -> dict[int, User]:
    if not student_ids:
        return {}
    rows = list(
        (
            await db.execute(
                select(User).where(
                    User.id.in_(student_ids),
                    User.role == UserRole.student,
                )
            )
        )
        .scalars()
        .all()
    )
    return {u.id: u for u in rows}


def _member_out(student: User) -> TeacherGroupMemberOut:
    return TeacherGroupMemberOut(
        student_id=student.id,
        username=student.username,
        nickname=(student.nickname or student.username or "").strip() or student.username,
        points=int(student.points or 0),
        avatar_id=resolve_avatar_preset(student),
        avatar_url=signed_avatar_url(student.avatar_key),
    )


async def _group_out(db: AsyncSession, group: TeacherGroup) -> TeacherGroupOut:
    member_rows = list(
        (
            await db.execute(
                select(TeacherGroupMember.student_id).where(
                    TeacherGroupMember.group_id == group.id
                )
            )
        )
        .scalars()
        .all()
    )
    member_ids = [int(sid) for sid in member_rows]
    students = await _load_students_map(db, member_ids)
    # 保持 member_ids 顺序稳定：按 id
    member_ids = sorted(students.keys())
    return TeacherGroupOut(
        id=group.id,
        name=group.name,
        sort_order=group.sort_order,
        member_ids=member_ids,
        members=[_member_out(students[sid]) for sid in member_ids],
        created_at=group.created_at,
    )


async def _get_owned_group(
    db: AsyncSession, *, group_id: int, teacher_id: int
) -> TeacherGroup:
    row = (
        await db.execute(
            select(TeacherGroup).where(
                TeacherGroup.id == group_id,
                TeacherGroup.teacher_id == teacher_id,
            )
        )
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="分组不存在")
    return row


async def _validate_student_ids(db: AsyncSession, member_ids: list[int]) -> list[int]:
    unique_ids = sorted({int(x) for x in member_ids if int(x) > 0})
    if not unique_ids:
        return []
    found = await _load_students_map(db, unique_ids)
    missing = [sid for sid in unique_ids if sid not in found]
    if missing:
        raise HTTPException(status_code=400, detail=f"无效学生: {missing[0]}")
    return unique_ids


async def _replace_members(
    db: AsyncSession, *, group_id: int, member_ids: list[int]
) -> None:
    await db.execute(
        delete(TeacherGroupMember).where(TeacherGroupMember.group_id == group_id)
    )
    for sid in member_ids:
        db.add(TeacherGroupMember(group_id=group_id, student_id=sid))


@router.get("", response_model=list[TeacherGroupOut])
async def list_groups(
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(TeacherGroup)
                .where(TeacherGroup.teacher_id == teacher.id)
                .order_by(TeacherGroup.sort_order, TeacherGroup.id)
            )
        )
        .scalars()
        .all()
    )
    return [await _group_out(db, g) for g in rows]


@router.post("", response_model=TeacherGroupOut, status_code=status.HTTP_201_CREATED)
async def create_group(
    body: TeacherGroupCreate,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    name = body.name.strip()
    if not name:
        raise HTTPException(status_code=400, detail="分组名称不能为空")
    member_ids = await _validate_student_ids(db, body.member_ids)
    row = TeacherGroup(
        teacher_id=teacher.id,
        name=name,
        sort_order=body.sort_order,
    )
    db.add(row)
    await db.flush()
    await _replace_members(db, group_id=row.id, member_ids=member_ids)
    await db.commit()
    await db.refresh(row)
    return await _group_out(db, row)


@router.patch("/{group_id}", response_model=TeacherGroupOut)
async def update_group(
    group_id: int,
    body: TeacherGroupUpdate,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_group(db, group_id=group_id, teacher_id=teacher.id)
    if body.name is not None:
        name = body.name.strip()
        if not name:
            raise HTTPException(status_code=400, detail="分组名称不能为空")
        row.name = name
    if body.sort_order is not None:
        row.sort_order = body.sort_order
    await db.commit()
    await db.refresh(row)
    return await _group_out(db, row)


@router.delete("/{group_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_group(
    group_id: int,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_group(db, group_id=group_id, teacher_id=teacher.id)
    await delete_cascade(db, TeacherGroup.__table__, TeacherGroup.id == row.id)
    await db.commit()


@router.put("/{group_id}/members", response_model=TeacherGroupOut)
async def put_group_members(
    group_id: int,
    body: TeacherGroupMembersPut,
    teacher: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    row = await _get_owned_group(db, group_id=group_id, teacher_id=teacher.id)
    member_ids = await _validate_student_ids(db, body.member_ids)
    await _replace_members(db, group_id=row.id, member_ids=member_ids)
    await db.commit()
    await db.refresh(row)
    return await _group_out(db, row)
