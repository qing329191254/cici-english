from __future__ import annotations

import tempfile
import uuid
from pathlib import PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import StreamingResponse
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

PLATFORMS = ("android", "ios")
_MAX_APK_BYTES = 180 * 1024 * 1024
_APK_CONTENT_TYPE = "application/vnd.android.package-archive"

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
    """稳定下载入口：经 ECS 内网从 OSS 拉流转发。

    阿里云禁止用默认 OSS 域名对外分发 APK（ApkDownloadForbidden），
    不能 302 到 *.oss-*.aliyuncs.com，须走自有域名/IP 反代。
    """
    row = await _get_or_create(db, "android")
    key = (row.apk_key or "").strip()
    if not key:
        raise HTTPException(status_code=404, detail="尚未上传安卓安装包")
    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="OSS 未配置，无法下载安装包",
        )
    try:
        chunks, _content_type, content_length = oss.iter_object(key)
    except oss.OssNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"读取安装包失败：{exc}",
        ) from exc

    version = (row.latest_version or "latest").strip().replace("/", "-") or "latest"
    filename = f"cici-{version}.apk"
    headers: dict[str, str] = {
        "Content-Disposition": f'attachment; filename="{filename}"',
        "Cache-Control": "no-store",
    }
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
        return AppDownloadLinkOut(
            platform=platform,  # type: ignore[arg-type]
            version=row.latest_version,
            download_url=url,
            available=bool(url),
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
    if not oss.is_configured():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="OSS 未配置，无法上传安装包",
        )

    suffix = PurePosixPath(file.filename or "").suffix.lower()
    content_type = (file.content_type or "").split(";")[0].strip().lower()
    if suffix != ".apk" and content_type not in {
        _APK_CONTENT_TYPE,
        "application/octet-stream",
    }:
        raise HTTPException(status_code=400, detail="请上传 .apk 文件")

    row = await _get_or_create(db, "android")
    key = oss.object_key("app", "releases", f"android_{uuid.uuid4().hex}.apk")

    total = 0
    with tempfile.SpooledTemporaryFile(max_size=8 * 1024 * 1024) as tmp:
        while True:
            chunk = await file.read(1024 * 1024)
            if not chunk:
                break
            total += len(chunk)
            if total > _MAX_APK_BYTES:
                raise HTTPException(status_code=400, detail="APK 不能超过 180MB")
            tmp.write(chunk)
        if total <= 0:
            raise HTTPException(status_code=400, detail="空文件")
        tmp.seek(0)
        try:
            oss.upload_fileobj(key, tmp, content_type=_APK_CONTENT_TYPE)
        except oss.OssNotConfiguredError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=str(exc),
            ) from exc
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=f"上传失败：{exc}",
            ) from exc

    row.apk_key = key
    row.download_url = _stable_android_apk_url()
    await db.commit()
    await db.refresh(row)
    return _out(row)
