from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import REVOKE_PASSWORD_RESET, require_admin, revoke_sessions
from app.core.security import hash_password
from app.db.cascade import delete_cascade
from app.db.models import User, UserRole
from app.db.session import get_db
from app.api.user_out import user_to_out
from app.schemas.users import ResetPasswordRequest, UserCreate, UserOut, UserUpdate

router = APIRouter(prefix="/admin/users", tags=["admin-users"])


def _to_out(user: User) -> UserOut:
    return user_to_out(user, online=False)


@router.get("", response_model=list[UserOut])
async def list_users(
    role: UserRole | None = None,
    active: bool | None = None,
    keyword: str | None = Query(default=None, max_length=64),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    stmt = select(User).order_by(User.id.desc())
    if role is not None:
        stmt = stmt.where(User.role == role)
    if active is not None:
        stmt = stmt.where(User.is_active.is_(active))
    result = await db.execute(stmt)
    users = list(result.scalars().all())
    if keyword:
        key = keyword.strip().lower()
        users = [
            u
            for u in users
            if key in u.username.lower()
            or key in (u.nickname or "").lower()
            or key in (u.class_name or "").lower()
        ]
    return [_to_out(u) for u in users]


@router.post("", response_model=UserOut, status_code=status.HTTP_201_CREATED)
async def create_user(
    body: UserCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    username = body.username.strip()
    if body.role == UserRole.admin:
        raise HTTPException(status_code=400, detail="不能通过接口创建管理员")

    exists = await db.execute(select(User).where(User.username == username))
    if exists.scalar_one_or_none() is not None:
        raise HTTPException(status_code=400, detail="手机号已存在")

    user = User(
        username=username,
        password_hash=hash_password(body.password),
        role=body.role,
        nickname=(body.nickname or "").strip() or username,
        class_name=(body.class_name or None),
        is_active=True,
        points=0,
    )
    db.add(user)
    try:
        await db.commit()
    except IntegrityError:
        await db.rollback()
        raise HTTPException(status_code=400, detail="手机号已存在") from None
    await db.refresh(user)
    return _to_out(user)


@router.patch("/{user_id}", response_model=UserOut)
async def update_user(
    user_id: int,
    body: UserUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(select(User).where(User.id == user_id))
    user = result.scalar_one_or_none()
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    if user.role == UserRole.admin and body.role is not None and body.role != UserRole.admin:
        raise HTTPException(status_code=400, detail="不能修改管理员角色")

    if body.nickname is not None:
        user.nickname = body.nickname.strip() or user.username
    if body.role is not None:
        if body.role == UserRole.admin:
            raise HTTPException(status_code=400, detail="不能设置为管理员")
        user.role = body.role
    if body.class_name is not None:
        user.class_name = body.class_name.strip() or None
    if body.is_active is not None:
        if user.role == UserRole.admin and not body.is_active:
            raise HTTPException(status_code=400, detail="不能禁用管理员")
        user.is_active = body.is_active
    if body.password is not None:
        user.password_hash = hash_password(body.password)
        revoke_sessions(user, REVOKE_PASSWORD_RESET)

    await db.commit()
    await db.refresh(user)
    return _to_out(user)


@router.post("/{user_id}/reset-password", response_model=UserOut)
async def reset_password(
    user_id: int,
    body: ResetPasswordRequest,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(select(User).where(User.id == user_id))
    user = result.scalar_one_or_none()
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    user.password_hash = hash_password(body.password)
    revoke_sessions(user, REVOKE_PASSWORD_RESET)
    await db.commit()
    await db.refresh(user)
    return _to_out(user)


@router.delete("/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_user(
    user_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(select(User).where(User.id == user_id))
    user = result.scalar_one_or_none()
    if user is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    if user.role == UserRole.admin:
        raise HTTPException(status_code=400, detail="不能删除管理员")
    await delete_cascade(db, User.__table__, User.id == user.id)
    await db.commit()
