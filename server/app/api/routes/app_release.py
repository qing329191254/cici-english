from __future__ import annotations

import hashlib
import logging
from pathlib import Path, PurePosixPath

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse, RedirectResponse, StreamingResponse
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
from app.services.asc_testflight import (
    IOS_FORCE_MIN_MARKER,
    asc_is_configured,
    get_asc_testflight_snapshot,
    ios_force_enabled,
)
from app.services.ios_release import effective_ios_release, resolve_ios_update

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


async def _out(row: AppReleaseConfig) -> AppReleaseOut:
    platform = row.platform
    compare_by = _compare_by(platform)
    force = ios_force_enabled(row.min_version, row.latest_version)
    if platform == "ios":
        eff = await effective_ios_release(row)
        asc = eff.asc
        return AppReleaseOut(
            platform="ios",
            compare_by="build",
            latest_version=eff.latest_version,
            min_version=eff.min_version,
            download_url=eff.download_url,
            title=row.title,
            changelog=row.changelog,
            enabled=row.enabled,
            updated_at=row.updated_at,
            asc_configured=asc.configured,
            asc_latest_approved_build=asc.approved_build,
            asc_public_link=asc.public_link,
            asc_last_sync_at=asc.last_sync_at,
            asc_last_error=asc.last_error,
            asc_latest_build=asc.latest_build,
            asc_latest_build_state=asc.latest_build_state,
            ios_force_update=force,
        )
    return AppReleaseOut(
        platform=platform,  # type: ignore[arg-type]
        compare_by=compare_by,  # type: ignore[arg-type]
        latest_version=row.latest_version,
        min_version=row.min_version,
        download_url=row.download_url,
        title=row.title,
        changelog=row.changelog,
        enabled=row.enabled,
        updated_at=row.updated_at,
        ios_force_update=force if platform == "ios" else None,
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
        min_raw = (row.min_version or "").strip()
        if min_raw not in ("0", IOS_FORCE_MIN_MARKER) and parse_build(min_raw) is None:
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
    if platform == "ios":
        kind, eff = await resolve_ios_update(row, current)
        return AppVersionCheckOut(
            update=kind,  # type: ignore[arg-type]
            platform="ios",
            compare_by="build",
            latest_version=eff.latest_version,
            min_version=eff.min_version,
            title=row.title or "发现新版本",
            changelog=row.changelog or "",
            download_url=eff.download_url if kind != "none" else "",
        )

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


@router.api_route("/app/android-apk", methods=["GET", "HEAD"])
async def download_android_apk(db: AsyncSession = Depends(get_db)):
    """稳定下载入口：有 OSS 下载域名时 302 直连 OSS；否则读 ECS 本地固定文件；旧 OSS 包仅作兼容回退。"""
    row = await _get_or_create(db, "android")
    version = (row.latest_version or "latest").strip().replace("/", "-") or "latest"
    filename = f"cici-{version}.apk"
    headers = {
        "Content-Disposition": f'attachment; filename="{filename}"',
        "Cache-Control": "no-store",
    }

    # 优先 302 到 OSS 备案域名（直连 OSS 带宽）；任何一步失败都回退 ECS 本地文件。
    oss_key = (row.apk_key or "").strip()
    if oss_key and not oss_key.startswith("local:") and oss.download_domain_enabled():
        try:
            if await run_in_threadpool(oss.object_exists, oss_key):
                url = oss.sign_download_url(
                    oss_key,
                    filename=filename,
                    content_type=_APK_CONTENT_TYPE,
                )
                return RedirectResponse(
                    url,
                    status_code=status.HTTP_302_FOUND,
                    headers={"Cache-Control": "no-store"},
                )
        except Exception:
            logger.warning("APK OSS redirect failed, fallback to ECS: %s", oss_key, exc_info=True)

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
    ios_row = await _get_or_create(db, "ios")
    ios_eff = await effective_ios_release(ios_row)
    ios_link = AppDownloadLinkOut(
        platform="ios",
        version=ios_eff.latest_version,
        download_url=ios_eff.download_url if ios_eff.download_url else "",
        available=bool(ios_eff.download_url),
    )
    return AppDownloadLinksOut(
        android=_link(android, "android"),
        ios=ios_link,
    )


@admin_router.get("", response_model=list[AppReleaseOut])
async def admin_list_releases(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    rows = []
    for platform in PLATFORMS:
        rows.append(await _get_or_create(db, platform))
    return [await _out(r) for r in rows]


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

    row = await _get_or_create(db, platform)

    if platform == "ios":
        minimum = body.min_version.strip()
        force = minimum == IOS_FORCE_MIN_MARKER or (
            parse_build(minimum) is not None
            and parse_build(body.latest_version.strip()) is not None
            and minimum == body.latest_version.strip()
            and minimum not in ("", "0")
        )
        if minimum not in ("", "0") and not force:
            force = ios_force_enabled(minimum, body.latest_version)
        row.min_version = IOS_FORCE_MIN_MARKER if force else "0"
        row.title = body.title.strip() or "发现新版本"
        row.changelog = body.changelog.strip()
        row.enabled = body.enabled
        if not asc_is_configured():
            latest = body.latest_version.strip()
            if latest and parse_build(latest) is not None:
                row.latest_version = latest
            url = body.download_url.strip()
            if url:
                row.download_url = url
        await db.commit()
        await db.refresh(row)
        return await _out(row)

    latest = body.latest_version.strip()
    minimum = body.min_version.strip()
    if not latest or not minimum:
        raise HTTPException(status_code=400, detail="版本号不能为空")
    _validate_markers(platform, latest, minimum)

    row.latest_version = latest
    row.min_version = minimum
    row.download_url = body.download_url.strip()
    row.title = body.title.strip() or "发现新版本"
    row.changelog = body.changelog.strip()
    row.enabled = body.enabled
    await db.commit()
    await db.refresh(row)
    return await _out(row)


@admin_router.post("/ios/asc-refresh", response_model=AppReleaseOut)
async def admin_refresh_ios_asc(
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    """手动触发一次 ASC 同步（绕过 10 分钟缓存），返回最新快照。"""
    row = await _get_or_create(db, "ios")
    await get_asc_testflight_snapshot(force_refresh=True)
    return await _out(row)


@admin_router.post("/android/apk", response_model=AppReleaseOut)
async def admin_upload_android_apk(
    file: UploadFile = File(...),
    _: User = Depends(require_admin),
    db: AsyncSession = Depends(get_db),
):
    """上传到 ECS 固定路径并覆盖旧包；若配置了 OSS 下载域名，同步一份到 OSS 供直连下载。"""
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
    digest = hashlib.sha256()
    try:
        with tmp_path.open("wb") as out:
            while True:
                chunk = await file.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > _MAX_APK_BYTES:
                    raise HTTPException(status_code=400, detail="APK 不能超过 180MB")
                digest.update(chunk)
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

    # 已绑定 OSS 备案域名时，把同一份包同步到 OSS（ECS 同城内网上传），下载走 OSS 直连；
    # 同步失败不影响上传，下载自动回退 ECS 本地文件。
    new_key = _APK_LOCAL_MARKER
    if oss.download_domain_enabled():
        candidate = oss.object_key("apk", f"cici-android-{digest.hexdigest()[:16]}.apk")

        def _push_to_oss() -> None:
            with dest.open("rb") as fh:
                oss.upload_fileobj(candidate, fh, _APK_CONTENT_TYPE)

        try:
            await run_in_threadpool(_push_to_oss)
            new_key = candidate
        except Exception:
            logger.warning("APK 同步 OSS 失败，回退 ECS 本地下载", exc_info=True)

    row.apk_key = new_key
    row.download_url = _stable_android_apk_url()
    await db.commit()
    await db.refresh(row)

    # 清理以前 OSS 上的旧包（与新包同名即内容相同，不能删；失败不影响本次上传）
    if (
        old_key
        and old_key != new_key
        and not old_key.startswith("local:")
        and oss.is_configured()
    ):
        try:
            oss.delete_object(old_key)
        except Exception:
            logger.warning("cleanup old OSS apk failed: %s", old_key, exc_info=True)

    return await _out(row)
