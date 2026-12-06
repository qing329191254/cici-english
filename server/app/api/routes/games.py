from __future__ import annotations

import uuid
from pathlib import PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_admin
from app.core import oss
from app.core.media_process import compress_image
from app.db.models import GameCatalog, User
from app.db.session import get_db
from app.schemas.games import GameCatalogOut, GameCatalogPublicOut, GameCatalogUpdate

router = APIRouter(tags=["games"])
admin_router = APIRouter(prefix="/admin/games", tags=["admin-games"])

_ALLOWED_COVER_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/gif": ".gif",
}
_MAX_COVER_BYTES = 2 * 1024 * 1024
_COVER_MAX_SIDE = 1280


def _signed_cover_url(cover_key: str | None) -> str | None:
    if not cover_key:
        return None
    if not oss.is_configured():
        return None
    try:
        return oss.sign_url(cover_key, expires=3600 * 24)
    except Exception:
        return None


def _game_out(row: GameCatalog) -> GameCatalogOut:
    return GameCatalogOut(
        id=row.id,
        key=row.key,
        title=row.title,
        cover_url=_signed_cover_url(row.cover_key),
        is_published=row.is_published,
        sort_order=row.sort_order,
    )


def _public_out(row: GameCatalog) -> GameCatalogPublicOut:
    return GameCatalogPublicOut(
        key=row.key,
        title=row.title,
        cover_url=_signed_cover_url(row.cover_key),
        sort_order=row.sort_order,
    )


@router.get("/games", response_model=list[GameCatalogPublicOut])
async def list_published_games(
    _: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(GameCatalog)
                .where(GameCatalog.is_published.is_(True))
                .order_by(GameCatalog.sort_order, GameCatalog.id)
            )
        ).scalars()
    )
    return [_public_out(r) for r in rows]


@admin_router.get("", response_model=list[GameCatalogOut])
async def admin_list_games(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = list(
        (
            await db.execute(
                select(GameCatalog).order_by(GameCatalog.sort_order, GameCatalog.id)
            )
        ).scalars()
    )
    return [_game_out(r) for r in rows]


@admin_router.patch("/{game_id}", response_model=GameCatalogOut)
async def admin_update_game(
    game_id: int,
    body: GameCatalogUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(GameCatalog).where(GameCatalog.id == game_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="游戏不存在")

    data = body.model_dump(exclude_unset=True)
    clear_cover = data.pop("clear_cover", None)
    if "title" in data and data["title"] is not None:
        row.title = data["title"].strip()
    if "is_published" in data and data["is_published"] is not None:
        row.is_published = data["is_published"]
    if "sort_order" in data and data["sort_order"] is not None:
        row.sort_order = data["sort_order"]
    if clear_cover:
        row.cover_key = None

    await db.commit()
    await db.refresh(row)
    return _game_out(row)


@admin_router.post("/{game_id}/cover", response_model=GameCatalogOut)
async def admin_upload_cover(
    game_id: int,
    file: UploadFile = File(...),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    row = (
        await db.execute(select(GameCatalog).where(GameCatalog.id == game_id))
    ).scalar_one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="游戏不存在")

    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="OSS 未配置，无法上传封面",
        )

    content_type = (file.content_type or "").split(";")[0].strip().lower()
    ext = _ALLOWED_COVER_TYPES.get(content_type)
    if ext is None:
        # 兜底：按文件名后缀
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
            raise HTTPException(
                status_code=400,
                detail="仅支持 jpg / png / webp / gif 封面",
            )

    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="空文件")
    if len(data) > _MAX_COVER_BYTES:
        raise HTTPException(status_code=400, detail="封面不能超过 2MB")

    try:
        data, content_type, ext = compress_image(data, max_side=_COVER_MAX_SIDE)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=400, detail=f"封面无法解析: {exc}") from exc

    key = oss.object_key("games", "covers", f"{row.key}_{uuid.uuid4().hex}{ext}")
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
            detail=f"封面上传失败: {exc}",
        ) from exc

    row.cover_key = key
    await db.commit()
    await db.refresh(row)
    return _game_out(row)
