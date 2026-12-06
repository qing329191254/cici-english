from __future__ import annotations

import logging
from pathlib import Path, PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse, StreamingResponse
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import require_admin
from app.core import oss
from app.core.config import settings
from app.db.models import AppReleaseConfig, User
from app.db.session import get_db
from app.schemas.app_release import (
    AppDownloadLinkOut,
    AppDownloadLinksOut,
    AppReleaseOut,
    AppReleaseUpdate,
    AppVersionCheckOut,
)
from app.services.app_version import parse_build, resolve_update

logger = logging.getLogger(__name__)

PLATFORMS = ("android", "ios")
_MAX_APK_BYTES = 180 * 1024 * 1024
_APK_CONTENT_TYPE = "application/vnd.android.package-archive"
# 固定本地路径：每次上传覆盖，不在磁盘累加
_APK_LOCAL_MARKER = "local:cici-android.apk"
_APK_RELATIVE_PATH = Path("data") / "apk" / "cici-android.apk"


def _android_apk_path() -> Path:
    return _APK_RELATIVE_PATH


def _android_apk_ready(row: AppReleaseConfig) -> bool:
    if _android_apk_path().is_file():
        return True
    key = (row.apk_key or "").strip()
    # 兼容尚未迁移的旧 OSS 包
    return bool(key) and not key.startswith("local:") and oss.is_configured()

router = APIRouter(tags=["app-release"])
admin_router = APIRouter(prefix="/admin/app-releases", tags=["admin-app-releases"])


def _compare_by(platform: str) -> str:
    return "build" if platform == "ios" else "version"


def _default_marker(platform: str) -> str:
    return "1" if platform == "ios" else "1.0.0"


def _stable_android_apk_url() -> str:
    base = settings.public_base_url.rstrip("/")
    api = settings.api_prefix.rstrip("/")
    return f"{base}{api}/app/android-apk"


def _out(row: AppReleaseConfig) -> AppReleaseOut:
    return AppReleaseOut(
        platform=row.platform,  # type: ignore[arg-type]
        compare_by=_compare_by(row.platform),  # type: ignore[arg-type]
        latest_version=row.latest_version,
        min_version=row.min_version,
        download_url=row.download_url,
        title=row.title,
        changelog=row.changelog,
        enabled=row.enabled,
        updated_at=row.updated_at,
    )


def _validate_markers(platform: str, latest: str, minimum: str) -> None:
    if platform == "ios":
        if parse_build(latest) is None or parse_build(minimum) is None:
            raise HTTPException(
                status_code=400,
                detail="iOS 请填写纯数字构建号（如 12），不要填 1.0.0 版本号",
            )


async def _get_or_create(db: AsyncSession, platform: str) -> AppReleaseConfig:
    row = (
        await db.execute(
            select(AppReleaseConfig).where(AppReleaseConfig.platform == platform)
        )
    ).scalar_one_or_none()
    if row is None:
        marker = _default_marker(platform)
        row = AppReleaseConfig(
            platform=platform,
            latest_version=marker,
            min_version=marker,
            download_url="",
            apk_key=None,
            title="发现新版本",
            changelog="",
            enabled=False,
        )
        db.add(row)
        await db.commit()
        await db.refresh(row)
        return row

    # 旧数据可能把 iOS 填成 1.0.0；自动纠正为构建号，避免误伤用户。
    if platform == "ios":
        dirty = False
        if parse_build(row.latest_version) is None:
            row.latest_version = "1"
            dirty = True
        if parse_build(row.min_version) is None:
            row.min_version = "1"
            dirty = True
        if dirty:
            row.enabled = False
            await db.commit()
            await db.refresh(row)
    return row


@router.get("/app/version", response_model=AppVersionCheckOut)
async def check_app_version(
    platform: str = Query(..., description="android 或 ios"),
    current: str = Query(
        "",
        description="android 填版本号如 1.0.0；ios 填构建号如 12",
    ),
    db: AsyncSession = Depends(get_db),
):
    platform = platform.strip().lower()
    if platform not in PLATFORMS:
        raise HTTPException(status_code=400, detail="platform 仅支持 android / ios")

    row = await _get_or_create(db, platform)
    compare_by = _compare_by(platform)
    kind = resolve_update(
        current=current,
        latest=row.latest_version,
        minimum=row.min_version,
        enabled=row.enabled,
        download_url=row.download_url,
        compare_by=compare_by,
    )
    return AppVersionCheckOut(
        update=kind,  # type: ignore[arg-type]
        platform=platform,  # type: ignore[arg-type]
        compare_by=compare_by,  # type: ignore[arg-type]
        latest_version=row.latest_version,
        min_version=row.min_version,
        title=row.title or "发现新版本",
        changelog=row.changelog or "",
        download_url=(row.download_url or "").strip() if kind != "none" else "",
    )


@router.get("/app/android-apk")
async def download_android_apk(db: AsyncSession = Depends(get_db)):
    """稳定下载入口：优先读 ECS 本地固定文件；旧 OSS 包仅作兼容回退。"""
    row = await _get_or_create(db, "android")
    version = (row.latest_version or "latest").strip().replace("/", "-") or "latest"
    filename = f"cici-{version}.apk"
    headers = {
        "Content-Disposition": f'attachment; filename="{filename}"',
        "Cache-Control": "no-store",
    }

    local = _android_apk_path()
    if local.is_file():
        return FileResponse(
            path=local,
            media_type=_APK_CONTENT_TYPE,
            filename=filename,
            headers={"Cache-Control": "no-store"},
        )

    key = (row.apk_key or "").strip()
    if not key or key.startswith("local:") or not oss.is_configured():
        raise HTTPException(status_code=404, detail="尚未上传安卓安装包")

    try:
        chunks, _content_type, content_length = oss.iter_object(key)
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"读取安装包失败：{exc}",
        ) from exc

    if content_length is not None:
        headers["Content-Length"] = str(content_length)
    return StreamingResponse(
        chunks,
        media_type=_APK_CONTENT_TYPE,
        headers=headers,
    )


@router.get("/app/download-links", response_model=AppDownloadLinksOut)
async def public_download_links(db: AsyncSession = Depends(get_db)):
    """下载页公开接口：返回后台已配置的安卓 / iOS 安装入口。"""

    def _link(row: AppReleaseConfig, platform: str) -> AppDownloadLinkOut:
        url = (row.download_url or "").strip()
        available = bool(url)
        if platform == "android":
            available = bool(url) and _android_apk_ready(row)
        return AppDownloadLinkOut(
            platform=platform,  # type: ignore[arg-type]
            version=row.latest_version,
            download_url=url if available else "",
            available=available,
        )

    android = await _get_or_create(db, "android")
    ios = await _get_or_create(db, "ios")
    return AppDownloadLinksOut(
        android=_link(android, "android"),
        ios=_link(ios, "ios"),
    )


@admin_router.get("", response_model=list[AppReleaseOut])
async def admin_list_releases(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = []
    for platform in PLATFORMS:
        rows.append(await _get_or_create(db, platform))
    return [_out(r) for r in rows]


@admin_router.put("/{platform}", response_model=AppReleaseOut)
async def admin_update_release(
    platform: str,
    body: AppReleaseUpdate,
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    platform = platform.strip().lower()
    if platform not in PLATFORMS:
        raise HTTPException(status_code=404, detail="未知平台")

    latest = body.latest_version.strip()
    minimum = body.min_version.strip()
    if not latest or not minimum:
        raise HTTPException(
            status_code=400,
            detail="构建号不能为空" if platform == "ios" else "版本号不能为空",
        )
    _validate_markers(platform, latest, minimum)

    row = await _get_or_create(db, platform)
    row.latest_version = latest
    row.min_version = minimum
    row.download_url = body.download_url.strip()
    row.title = body.title.strip() or "发现新版本"
    row.changelog = body.changelog.strip()
    row.enabled = body.enabled
    await db.commit()
    await db.refresh(row)
    return _out(row)


@admin_router.post("/android/apk", response_model=AppReleaseOut)
async def admin_upload_android_apk(
    file: UploadFile = File(...),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    """上传到 ECS 固定路径并覆盖旧包，不经 OSS、不在磁盘累加历史包。"""
    suffix = PurePosixPath(file.filename or "").suffix.lower()
    content_type = (file.content_type or "").split(";")[0].strip().lower()
    if suffix != ".apk" and content_type not in {
        _APK_CONTENT_TYPE,
        "application/octet-stream",
    }:
        raise HTTPException(status_code=400, detail="请上传 .apk 文件")

    row = await _get_or_create(db, "android")
    old_key = (row.apk_key or "").strip()

    dest = _android_apk_path()
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = dest.with_suffix(".apk.uploading")

    total = 0
    try:
        with tmp_path.open("wb") as out:
            while True:
                chunk = await file.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > _MAX_APK_BYTES:
                    raise HTTPException(status_code=400, detail="APK 不能超过 180MB")
                out.write(chunk)
        if total <= 0:
            raise HTTPException(status_code=400, detail="空文件")
        tmp_path.replace(dest)
    except HTTPException:
        tmp_path.unlink(missing_ok=True)
        raise
    except Exception as exc:
        tmp_path.unlink(missing_ok=True)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"保存安装包失败：{exc}",
        ) from exc

    row.apk_key = _APK_LOCAL_MARKER
    row.download_url = _stable_android_apk_url()
    await db.commit()
    await db.refresh(row)

    # 若以前存在 OSS 上的累加对象，尽量删掉（失败不影响本次上传）
    if old_key and not old_key.startswith("local:") and oss.is_configured():
        try:
            oss.delete_object(old_key)
        except Exception:
            logger.warning("cleanup old OSS apk failed: %s", old_key, exc_info=True)

    return _out(row)
