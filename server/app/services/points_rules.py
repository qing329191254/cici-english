from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import PointsSettings

DEFAULT_HOMEWORK_SUBMIT_POINTS = 5


async def get_points_settings(db: AsyncSession) -> PointsSettings | None:
    return (
        await db.execute(select(PointsSettings).order_by(PointsSettings.id).limit(1))
    ).scalar_one_or_none()


async def ensure_points_settings(db: AsyncSession) -> PointsSettings:
    row = await get_points_settings(db)
    if row is None:
        row = PointsSettings(homework_submit_points=DEFAULT_HOMEWORK_SUBMIT_POINTS)
        db.add(row)
        await db.flush()
    return row


async def homework_submit_points(db: AsyncSession) -> int:
    row = await get_points_settings(db)
    if row is None:
        return DEFAULT_HOMEWORK_SUBMIT_POINTS
    return int(row.homework_submit_points or 0)
