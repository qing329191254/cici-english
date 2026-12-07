from __future__ import annotations

from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.avatar_util import resolve_avatar_preset, signed_avatar_url
from app.api.deps import get_current_user
from app.db.models import PresenceStatus, User, UserRole
from app.db.session import get_db
from app.schemas.presence import DirectoryUserOut, PresenceHeartbeatIn, PresenceOut

router = APIRouter(tags=["presence"])

# 心跳超时视为离线
PRESENCE_TTL_SECONDS = 60


def avatar_id_for_user(user_id: int) -> str:
    from app.api.avatar_util import default_avatar_preset

    return default_avatar_preset(user_id)


def effective_status(user: User, *, now: datetime | None = None) -> PresenceStatus:
    raw = (user.presence_status or PresenceStatus.offline.value).strip().lower()
    try:
        status = PresenceStatus(raw)
    except ValueError:
        status = PresenceStatus.offline
    if status == PresenceStatus.offline:
        return PresenceStatus.offline
    last = user.last_seen_at
    if last is None:
        return PresenceStatus.offline
    if last.tzinfo is None:
        last = last.replace(tzinfo=timezone.utc)
    stamp = now or datetime.now(timezone.utc)
    if stamp - last > timedelta(seconds=PRESENCE_TTL_SECONDS):
        return PresenceStatus.offline
    return status


@router.post("/presence/heartbeat", response_model=PresenceOut)
async def heartbeat(
    body: PresenceHeartbeatIn,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    status = body.status
    if status == PresenceStatus.offline:
        status = PresenceStatus.idle
    user.presence_status = status.value
    user.last_seen_at = datetime.now(timezone.utc)
    await db.commit()
    return PresenceOut(
        status=status,
        last_seen_at=user.last_seen_at.isoformat() if user.last_seen_at else None,
    )


@router.get("/users/directory", response_model=list[DirectoryUserOut])
async def user_directory(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    # 老师拉人：含禁用账号；可给任意在线状态的人发作业
    rows = list(
        (
            await db.execute(
                select(User)
                .where(
                    User.role != UserRole.admin,
                    User.id != user.id,
                )
                .order_by(User.id)
            )
        ).scalars()
    )
    now = datetime.now(timezone.utc)
    out: list[DirectoryUserOut] = []
    for row in rows:
        status = effective_status(row, now=now)
        out.append(
            DirectoryUserOut(
                id=row.id,
                username=row.username,
                nickname=(row.nickname or row.username or "").strip() or row.username,
                role=row.role,
                status=status,
                avatar_id=resolve_avatar_preset(row),
                avatar_url=signed_avatar_url(row.avatar_key),
                is_active=bool(row.is_active),
                class_name=row.class_name,
                points=int(row.points or 0) if row.role == UserRole.student else 0,
            )
        )
    # 空闲优先
    rank = {
        PresenceStatus.idle: 0,
        PresenceStatus.studying: 1,
        PresenceStatus.gaming: 2,
        PresenceStatus.offline: 3,
    }
    out.sort(key=lambda u: (rank.get(u.status, 9), u.nickname.lower(), u.id))
    return out
