from __future__ import annotations

import re
import secrets
import uuid
from datetime import datetime, timezone
from pathlib import PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from sqlalchemy import func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased
from sqlalchemy.sql import ColumnElement

from app.api.deps import get_current_user, require_admin, require_teacher
from app.core import oss
from app.core.media_process import compress_image
from app.db.models import (
    MallGift,
    MallGiftKind,
    MallOrder,
    MallOrderStatus,
    PointsLedger,
    User,
    UserRole,
)
from app.db.session import get_db
from app.schemas.mall import (
    AdminPointsLedgerOut,
    AdminPointsLedgerPageOut,
    MallGiftCreate,
    MallGiftOut,
    MallGiftUpdate,
    MallOrderOut,
    MallOrderPageOut,
    MallRedeemRequest,
    PointsAdjustRequest,
    PointsLedgerOut,
    PointsLedgerPageOut,
    PointsSettingsOut,
    PointsSettingsUpdate,
    TeacherPointsAdjustOut,
    TeacherPointsAdjustPageOut,
)
from app.services.points_rules import ensure_points_settings, homework_submit_points

_ALLOWED_ICON_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/gif": ".gif",
}
_MAX_ICON_BYTES = 2 * 1024 * 1024
_ICON_MAX_SIDE = 512


def _signed_icon_url(icon_key: str | None) -> str | None:
    if not icon_key or not oss.is_configured():
        return None
    try:
        return oss.sign_url(icon_key, expires=3600 * 24)
    except Exception:
        return None


def _gift_out(row: MallGift) -> MallGiftOut:
    return MallGiftOut(
        id=row.id,
        slug=row.slug,
        title=row.title,
        cost=row.cost,
        kind=row.kind,
        description=row.description or "",
        stock=row.stock,
        enabled=row.enabled,
        sort_order=row.sort_order,
        icon_url=_signed_icon_url(row.icon_key),
    )


def _auto_gift_slug(title: str) -> str:
    base = re.sub(r"[^a-zA-Z0-9]+", "-", title.strip().lower()).strip("-")
    if not base:
        base = "gift"
    return f"{base[:40]}-{uuid.uuid4().hex[:8]}"

points_router = APIRouter(prefix="/points", tags=["points"])
mall_router = APIRouter(prefix="/mall", tags=["mall"])
teacher_router = APIRouter(prefix="/teacher/points", tags=["teacher-points"])
admin_mall_router = APIRouter(prefix="/admin/mall", tags=["admin-mall"])
admin_points_router = APIRouter(prefix="/admin/points", tags=["admin-points"])


async def _resolve_student(db: AsyncSession, body: PointsAdjustRequest) -> User:
    if body.user_id is not None:
        row = (await db.execute(select(User).where(User.id == body.user_id))).scalar_one_or_none()
    elif body.username:
        row = (
            await db.execute(select(User).where(User.username == body.username.strip()))
        ).scalar_one_or_none()
    else:
        raise HTTPException(status_code=400, detail="请提供 username 或 user_id")
    if row is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    if row.role != UserRole.student:
        raise HTTPException(status_code=400, detail="只能调整学生积分")
    return row


async def _apply_points_adjust(
    db: AsyncSession,
    *,
    student: User,
    delta: int,
    title: str,
    actor: User,
) -> User:
    if delta == 0:
        raise HTTPException(status_code=400, detail="变动积分不能为 0")
    reason = title.strip()
    if not reason:
        raise HTTPException(status_code=400, detail="请填写调整说明")
    next_points = student.points + delta
    if next_points < 0:
        raise HTTPException(status_code=400, detail="积分不足")
    student.points = next_points
    db.add(
        PointsLedger(
            user_id=student.id,
            delta=delta,
            title=reason,
            actor_user_id=actor.id,
        )
    )
    await db.commit()
    await db.refresh(student)
    return student


def _ilike_contains(column: ColumnElement[str], q: str):
    escaped = q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return column.ilike(f"%{escaped}%", escape="\\")


@points_router.get("/ledger", response_model=PointsLedgerPageOut)
async def my_ledger(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=20, ge=1, le=50),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    stmt = select(PointsLedger).where(PointsLedger.user_id == user.id)
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(_ilike_contains(PointsLedger.title, keyword))
    rows = list(
        (
            await db.execute(
                stmt.order_by(PointsLedger.id.desc()).offset(offset).limit(limit + 1)
            )
        ).scalars().all()
    )
    has_more = len(rows) > limit
    items = rows[:limit]
    return PointsLedgerPageOut(
        items=[PointsLedgerOut.model_validate(r) for r in items],
        has_more=has_more,
        offset=offset,
        limit=limit,
    )


@mall_router.get("/gifts", response_model=list[MallGiftOut])
async def list_gifts(
    _: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    q: str | None = Query(default=None, max_length=64),
):
    stmt = select(MallGift).where(MallGift.enabled.is_(True))
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(
            or_(
                _ilike_contains(MallGift.title, keyword),
                _ilike_contains(MallGift.description, keyword),
            )
        )
    rows = list(
        (
            await db.execute(stmt.order_by(MallGift.sort_order, MallGift.id))
        ).scalars().all()
    )
    return [_gift_out(r) for r in rows]


def _order_out(
    order: MallOrder,
    *,
    gift_slug: str = "",
    username: str = "",
    nickname: str = "",
) -> MallOrderOut:
    return MallOrderOut(
        id=order.id,
        gift_id=order.gift_id,
        gift_slug=gift_slug,
        gift_title=order.gift_title,
        cost=order.cost,
        kind=order.kind,
        status=order.status,
        verify_code=order.verify_code,
        created_at=order.created_at,
        verified_at=order.verified_at,
        user_id=order.user_id,
        username=username,
        nickname=nickname,
        user_deleted=order.user_id is None,
    )


async def _user_label(db: AsyncSession, order: MallOrder) -> tuple[str, str]:
    row = None
    if order.user_id is not None:
        row = (
            await db.execute(select(User).where(User.id == order.user_id))
        ).scalar_one_or_none()
    if row is None:
        return order.user_username, order.user_nickname or order.user_username
    return row.username, row.nickname or row.username


@mall_router.get("/orders", response_model=MallOrderPageOut)
async def my_orders(
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=20, ge=1, le=50),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    pending_count = int(
        (
            await db.execute(
                select(func.count())
                .select_from(MallOrder)
                .where(
                    MallOrder.user_id == user.id,
                    MallOrder.status == MallOrderStatus.pending,
                )
            )
        ).scalar_one()
        or 0
    )

    stmt = (
        select(MallOrder, MallGift.slug)
        .outerjoin(MallGift, MallGift.id == MallOrder.gift_id)
        .where(MallOrder.user_id == user.id)
    )
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(
            or_(
                _ilike_contains(MallOrder.gift_title, keyword),
                _ilike_contains(MallOrder.verify_code, keyword),
            )
        )
    rows = list(
        (
            await db.execute(
                stmt.order_by(MallOrder.id.desc()).offset(offset).limit(limit + 1)
            )
        ).all()
    )
    has_more = len(rows) > limit
    page_rows = rows[:limit]
    items = [
        _order_out(
            order,
            gift_slug=slug or "",
            username=user.username,
            nickname=user.nickname or user.username,
        )
        for order, slug in page_rows
    ]
    return MallOrderPageOut(
        items=items,
        has_more=has_more,
        offset=offset,
        limit=limit,
        pending_count=pending_count,
    )


@mall_router.post("/redeem", response_model=MallOrderOut, status_code=status.HTTP_201_CREATED)
async def redeem_gift(
    body: MallRedeemRequest,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    gift = (
        await db.execute(select(MallGift).where(MallGift.id == body.gift_id, MallGift.enabled.is_(True)))
    ).scalar_one_or_none()
    if gift is None:
        raise HTTPException(status_code=404, detail="礼品不存在或已下架")

    cost = int(gift.cost)
    points_result = await db.execute(
        update(User)
        .where(User.id == user.id, User.points >= cost)
        .values(points=User.points - cost)
    )
    if points_result.rowcount != 1:
        await db.rollback()
        raise HTTPException(status_code=400, detail="积分不足")

    stock_result = await db.execute(
        update(MallGift)
        .where(
            MallGift.id == gift.id,
            MallGift.enabled.is_(True),
            MallGift.stock > 0,
        )
        .values(stock=MallGift.stock - 1)
    )
    if stock_result.rowcount != 1:
        await db.rollback()
        raise HTTPException(status_code=400, detail="库存不足")

    await db.refresh(user)
    await db.refresh(gift)
    # 兼容旧字段；发放由运营后台决定，不再走核销码
    code = f"CICI-{secrets.token_hex(3).upper()}"
    order = MallOrder(
        user_id=user.id,
        user_username=user.username,
        user_nickname=user.nickname or user.username,
        gift_id=gift.id,
        gift_title=gift.title,
        cost=gift.cost,
        kind=gift.kind,
        status=MallOrderStatus.pending,
        verify_code=code,
        verified_at=None,
    )
    db.add(
        PointsLedger(
            user_id=user.id,
            delta=-gift.cost,
            title=f"兑换：{gift.title}",
            actor_user_id=None,
        )
    )
    db.add(order)
    await db.commit()
    await db.refresh(order)
    return _order_out(
        order,
        gift_slug=gift.slug,
        username=user.username,
        nickname=user.nickname or user.username,
    )


async def _fulfill_order(db: AsyncSession, order_id: int, actor: User) -> MallOrderOut:
    order = (await db.execute(select(MallOrder).where(MallOrder.id == order_id))).scalar_one_or_none()
    if order is None:
        raise HTTPException(status_code=404, detail="订单不存在")
    if order.status == MallOrderStatus.verified:
        raise HTTPException(status_code=400, detail="订单已发放")
    order.status = MallOrderStatus.verified
    order.verified_at = datetime.now(timezone.utc)
    order.verified_by_user_id = actor.id
    await db.commit()
    await db.refresh(order)
    gift = (await db.execute(select(MallGift).where(MallGift.id == order.gift_id))).scalar_one_or_none()
    username, nickname = await _user_label(db, order)
    return _order_out(
        order,
        gift_slug=gift.slug if gift else "",
        username=username,
        nickname=nickname,
    )


@teacher_router.post("/adjust")
async def teacher_adjust_points(
    body: PointsAdjustRequest,
    actor: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
):
    student = await _resolve_student(db, body)
    await _apply_points_adjust(db, student=student, delta=body.delta, title=body.title, actor=actor)
    return {"ok": True, "points": student.points}


@teacher_router.get("/adjustments", response_model=TeacherPointsAdjustPageOut)
async def teacher_list_adjustments(
    actor: User = Depends(require_teacher),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=20, ge=1, le=50),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    stmt = (
        select(PointsLedger, User)
        .join(User, User.id == PointsLedger.user_id)
        .where(PointsLedger.actor_user_id == actor.id)
    )
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(
            or_(
                _ilike_contains(PointsLedger.title, keyword),
                _ilike_contains(User.username, keyword),
                _ilike_contains(User.nickname, keyword),
            )
        )
    rows = list(
        (
            await db.execute(
                stmt.order_by(PointsLedger.id.desc()).offset(offset).limit(limit + 1)
            )
        ).all()
    )
    has_more = len(rows) > limit
    page_rows = rows[:limit]
    items = [
        TeacherPointsAdjustOut(
            id=ledger.id,
            student_user_id=student.id,
            student_username=student.username,
            student_nickname=student.nickname or student.username,
            delta=ledger.delta,
            title=ledger.title,
            created_at=ledger.created_at,
        )
        for ledger, student in page_rows
    ]
    return TeacherPointsAdjustPageOut(
        items=items,
        has_more=has_more,
        offset=offset,
        limit=limit,
    )


@admin_points_router.post("/adjust")
async def admin_adjust_points(
    body: PointsAdjustRequest,
    actor: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    student = await _resolve_student(db, body)
    await _apply_points_adjust(db, student=student, delta=body.delta, title=body.title, actor=actor)
    return {"ok": True, "points": student.points}


@admin_points_router.get("/settings", response_model=PointsSettingsOut)
async def admin_get_points_settings(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    return PointsSettingsOut(homework_submit_points=await homework_submit_points(db))


@admin_points_router.put("/settings", response_model=PointsSettingsOut)
async def admin_update_points_settings(
    body: PointsSettingsUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = await ensure_points_settings(db)
    row.homework_submit_points = body.homework_submit_points
    await db.commit()
    return PointsSettingsOut(homework_submit_points=body.homework_submit_points)


@admin_points_router.get("/ledger", response_model=AdminPointsLedgerPageOut)
async def admin_user_ledger(
    user_id: int = Query(..., ge=1),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    q: str | None = Query(default=None, max_length=64),
):
    student = (
        await db.execute(select(User).where(User.id == user_id))
    ).scalar_one_or_none()
    if student is None:
        raise HTTPException(status_code=404, detail="用户不存在")
    if student.role != UserRole.student:
        raise HTTPException(status_code=400, detail="仅支持查看学生积分明细")

    actor = aliased(User)
    stmt = (
        select(PointsLedger, actor)
        .outerjoin(actor, actor.id == PointsLedger.actor_user_id)
        .where(PointsLedger.user_id == user_id)
    )
    keyword = (q or "").strip()
    if keyword:
        stmt = stmt.where(_ilike_contains(PointsLedger.title, keyword))
    rows = list(
        (
            await db.execute(
                stmt.order_by(PointsLedger.id.desc()).offset(offset).limit(limit + 1)
            )
        ).all()
    )
    has_more = len(rows) > limit
    page_rows = rows[:limit]
    items = [
        AdminPointsLedgerOut(
            id=ledger.id,
            user_id=ledger.user_id,
            delta=ledger.delta,
            title=ledger.title,
            created_at=ledger.created_at,
            actor_user_id=ledger.actor_user_id,
            actor_username=(actor_row.username if actor_row is not None else ""),
            actor_nickname=(actor_row.nickname if actor_row is not None else ""),
        )
        for ledger, actor_row in page_rows
    ]
    return AdminPointsLedgerPageOut(
        items=items,
        has_more=has_more,
        offset=offset,
        limit=limit,
        points=student.points,
    )


@admin_mall_router.get("/gifts", response_model=list[MallGiftOut])
async def admin_list_gifts(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (await db.execute(select(MallGift).order_by(MallGift.sort_order, MallGift.id))).scalars().all()
    )
    return [_gift_out(r) for r in rows]


@admin_mall_router.post("/gifts", response_model=MallGiftOut, status_code=status.HTTP_201_CREATED)
async def admin_create_gift(
    body: MallGiftCreate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    raw_slug = (body.slug or "").strip()
    slug = raw_slug or _auto_gift_slug(body.title)
    exists = (
        await db.execute(select(MallGift).where(MallGift.slug == slug))
    ).scalar_one_or_none()
    if exists is not None:
        if raw_slug:
            raise HTTPException(status_code=400, detail="内部标识冲突，请重试")
        slug = _auto_gift_slug(body.title)
    row = MallGift(
        slug=slug,
        title=body.title.strip(),
        cost=body.cost,
        # 商城仅支持实物礼品；兼容旧字段但统一落 offline
        kind=MallGiftKind.offline,
        description=body.description or "",
        stock=body.stock,
        enabled=body.enabled,
        sort_order=body.sort_order,
    )
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return _gift_out(row)


@admin_mall_router.patch("/gifts/{gift_id}", response_model=MallGiftOut)
async def admin_update_gift(
    gift_id: int,
    body: MallGiftUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (await db.execute(select(MallGift).where(MallGift.id == gift_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="礼品不存在")
    # slug 仅保留兼容，运营后台不再编辑
    if body.slug is not None:
        slug = body.slug.strip()
        clash = (
            await db.execute(select(MallGift).where(MallGift.slug == slug, MallGift.id != gift_id))
        ).scalar_one_or_none()
        if clash is not None:
            raise HTTPException(status_code=400, detail="slug 已存在")
        row.slug = slug
    if body.title is not None:
        row.title = body.title.strip()
    if body.cost is not None:
        row.cost = body.cost
    # 商城仅实物礼品；编辑时一并纠正历史 virtual
    row.kind = MallGiftKind.offline
    if body.description is not None:
        row.description = body.description
    if body.stock is not None:
        row.stock = body.stock
    if body.enabled is not None:
        row.enabled = body.enabled
    if body.sort_order is not None:
        row.sort_order = body.sort_order
    if body.clear_icon:
        row.icon_key = None
    await db.commit()
    await db.refresh(row)
    return _gift_out(row)


@admin_mall_router.post("/gifts/{gift_id}/icon", response_model=MallGiftOut)
async def admin_upload_gift_icon(
    gift_id: int,
    file: UploadFile = File(...),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (await db.execute(select(MallGift).where(MallGift.id == gift_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="礼品不存在")
    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="OSS 未配置，无法上传图标",
        )

    content_type = (file.content_type or "").split(";")[0].strip().lower()
    ext = _ALLOWED_ICON_TYPES.get(content_type)
    if ext is None:
        suffix = PurePosixPath(file.filename or "").suffix.lower()
        if suffix in {".jpg", ".jpeg"}:
            ext = ".jpg"
            content_type = "image/jpeg"
        elif suffix == ".png":
            ext = ".png"
            content_type = "image/png"
        elif suffix == ".webp":
            ext = ".webp"
            content_type = "image/webp"
        elif suffix == ".gif":
            ext = ".gif"
            content_type = "image/gif"
        else:
            raise HTTPException(status_code=400, detail="仅支持 jpg / png / webp / gif")

    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="空文件")
    if len(data) > _MAX_ICON_BYTES:
        raise HTTPException(status_code=400, detail="图标不能超过 2MB")

    try:
        data, content_type, ext = compress_image(data, max_side=_ICON_MAX_SIDE)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=400, detail=f"图标无法解析: {exc}") from exc

    key = oss.object_key("mall", "gifts", f"{row.id}_{uuid.uuid4().hex}{ext}")
    try:
        oss.upload_bytes(key, data, content_type=content_type)
    except oss.OssNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"图标上传失败: {exc}",
        ) from exc

    row.icon_key = key
    await db.commit()
    await db.refresh(row)
    return _gift_out(row)


@admin_mall_router.delete("/gifts/{gift_id}", status_code=status.HTTP_204_NO_CONTENT)
async def admin_delete_gift(
    gift_id: int,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (await db.execute(select(MallGift).where(MallGift.id == gift_id))).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="礼品不存在")
    await db.delete(row)
    await db.commit()


@admin_mall_router.get("/orders", response_model=list[MallOrderOut])
async def admin_list_orders(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list((await db.execute(select(MallOrder).order_by(MallOrder.id.desc()))).scalars().all())
    out: list[MallOrderOut] = []
    for o in rows:
        gift = (await db.execute(select(MallGift).where(MallGift.id == o.gift_id))).scalar_one_or_none()
        username, nickname = await _user_label(db, o)
        out.append(
            _order_out(
                o,
                gift_slug=gift.slug if gift else "",
                username=username,
                nickname=nickname,
            )
        )
    return out


@admin_mall_router.post("/orders/{order_id}/verify", response_model=MallOrderOut)
async def admin_fulfill_order(
    order_id: int,
    actor: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    """标记礼品已发放（路径保留 /verify 兼容旧客户端）。"""
    return await _fulfill_order(db, order_id, actor)