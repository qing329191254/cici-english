"""App Store Connect：拉取已通过 Beta 审核的 TestFlight 构建与公测链接。"""

from __future__ import annotations

import logging
import time
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx
import jwt

from app.core.config import settings
from app.services.app_version import compare_builds, parse_build

logger = logging.getLogger(__name__)

ASC_API_BASE = "https://api.appstoreconnect.apple.com"
_CACHE_TTL_SECONDS = 600
_JWT_TTL_SECONDS = 19 * 60

IN_BETA_TESTING = "IN_BETA_TESTING"

# iOS 后台用 min_version 存强制更新开关（与 ASC 动态 latest 解耦）
IOS_FORCE_MIN_MARKER = "__force__"


@dataclass(frozen=True)
class AscTestFlightSnapshot:
    configured: bool
    approved_build: str | None
    public_link: str | None
    last_sync_at: datetime | None
    last_error: str | None
    from_cache: bool
    # 最新上传构建号及其 Beta 审核状态（原始 externalBuildState，如 WAITING_FOR_BETA_REVIEW）
    latest_build: str | None = None
    latest_build_state: str | None = None


_cache: AscTestFlightSnapshot | None = None
_cache_expires_at: float = 0.0
_last_good: AscTestFlightSnapshot | None = None


def asc_is_configured() -> bool:
    return bool(
        settings.asc_issuer_id.strip()
        and settings.asc_key_id.strip()
        and settings.asc_private_key_path.strip()
    )


def ios_force_enabled(min_version: str, latest_version: str) -> bool:
    """是否开启强制更新（兼容旧数据：min 与 latest 同为构建号）。"""
    minimum = (min_version or "").strip()
    if minimum == "0":
        return False
    if minimum == IOS_FORCE_MIN_MARKER:
        return True
    latest = (latest_version or "").strip()
    if parse_build(minimum) is None or parse_build(latest) is None:
        return False
    return minimum == latest and minimum != "0"


def _read_private_key() -> str | None:
    path = Path(settings.asc_private_key_path.strip())
    if not path.is_file():
        return None
    try:
        return path.read_text(encoding="utf-8")
    except OSError as exc:
        logger.warning("read ASC private key failed: %s", exc)
        return None


def _make_jwt() -> str | None:
    key = _read_private_key()
    if not key:
        return None
    now = int(time.time())
    payload = {
        "iss": settings.asc_issuer_id.strip(),
        "iat": now,
        "exp": now + _JWT_TTL_SECONDS,
        "aud": "appstoreconnect-v1",
    }
    headers = {"kid": settings.asc_key_id.strip(), "typ": "JWT"}
    try:
        return jwt.encode(payload, key, algorithm="ES256", headers=headers)
    except Exception as exc:
        logger.warning("ASC JWT encode failed: %s", exc)
        return None


def _beta_detail_map(included: list[dict[str, Any]] | None) -> dict[str, str]:
    out: dict[str, str] = {}
    for item in included or []:
        if item.get("type") != "buildBetaDetails":
            continue
        state = (item.get("attributes") or {}).get("externalBuildState") or ""
        out[str(item.get("id", ""))] = str(state)
    return out


def _pick_approved_build(payload: dict[str, Any]) -> str | None:
    details = _beta_detail_map(payload.get("included"))
    candidates: list[str] = []
    for row in payload.get("data") or []:
        if row.get("type") != "builds":
            continue
        attrs = row.get("attributes") or {}
        if attrs.get("expired"):
            continue
        version = str(attrs.get("version") or "").strip()
        if parse_build(version) is None:
            continue
        rel = (row.get("relationships") or {}).get("buildBetaDetail") or {}
        ref = rel.get("data") or {}
        detail_id = str(ref.get("id") or "")
        if details.get(detail_id) != IN_BETA_TESTING:
            continue
        candidates.append(version)

    if not candidates:
        return None

    best = candidates[0]
    for item in candidates[1:]:
        if compare_builds(item, best) > 0:
            best = item
    return best


def _pick_latest_build(payload: dict[str, Any]) -> tuple[str | None, str | None]:
    """最新上传的构建号及其 Beta 审核状态（调用方已按 uploadedDate 倒序）。"""
    details = _beta_detail_map(payload.get("included"))
    for row in payload.get("data") or []:
        if row.get("type") != "builds":
            continue
        attrs = row.get("attributes") or {}
        version = str(attrs.get("version") or "").strip()
        if not version:
            continue
        rel = (row.get("relationships") or {}).get("buildBetaDetail") or {}
        ref = rel.get("data") or {}
        state = details.get(str(ref.get("id") or ""), "")
        if not state and attrs.get("expired"):
            state = "EXPIRED"
        return version, state or None
    return None, None


def _pick_public_link(payload: dict[str, Any]) -> str | None:
    for row in payload.get("data") or []:
        if row.get("type") != "betaGroups":
            continue
        attrs = row.get("attributes") or {}
        if attrs.get("isInternalGroup"):
            continue
        if not attrs.get("publicLinkEnabled"):
            continue
        link = str(attrs.get("publicLink") or "").strip()
        if link:
            return link
    return None


async def _asc_get(client: httpx.AsyncClient, token: str, path: str) -> dict[str, Any]:
    resp = await client.get(
        f"{ASC_API_BASE}{path}",
        headers={"Authorization": f"Bearer {token}"},
        timeout=30.0,
    )
    resp.raise_for_status()
    return resp.json()


async def _fetch_from_asc() -> tuple[str | None, str | None, str | None, str | None]:
    token = _make_jwt()
    if not token:
        raise RuntimeError("无法生成 App Store Connect JWT")

    app_id = settings.asc_app_id.strip()
    async with httpx.AsyncClient() as client:
        builds = await _asc_get(
            client,
            token,
            f"/v1/builds?filter[app]={app_id}&sort=-uploadedDate&include=buildBetaDetail&limit=10",
        )
        groups = await _asc_get(client, token, f"/v1/apps/{app_id}/betaGroups")
    latest_build, latest_state = _pick_latest_build(builds)
    return _pick_approved_build(builds), _pick_public_link(groups), latest_build, latest_state


def _snapshot(
    *,
    configured: bool,
    approved_build: str | None,
    public_link: str | None,
    last_sync_at: datetime | None,
    last_error: str | None,
    from_cache: bool,
    latest_build: str | None = None,
    latest_build_state: str | None = None,
) -> AscTestFlightSnapshot:
    return AscTestFlightSnapshot(
        configured=configured,
        approved_build=approved_build,
        public_link=public_link,
        last_sync_at=last_sync_at,
        last_error=last_error,
        from_cache=from_cache,
        latest_build=latest_build,
        latest_build_state=latest_build_state,
    )


async def get_asc_testflight_snapshot(*, force_refresh: bool = False) -> AscTestFlightSnapshot:
    """带 TTL 缓存；失败时返回上次成功结果，不向调用方抛异常。"""
    global _cache, _cache_expires_at, _last_good

    configured = asc_is_configured()
    if not configured:
        return _snapshot(
            configured=False,
            approved_build=None,
            public_link=None,
            last_sync_at=None,
            last_error=None,
            from_cache=False,
        )

    now = time.monotonic()
    if (
        not force_refresh
        and _cache is not None
        and now < _cache_expires_at
        and _cache.configured
    ):
        return _cache

    try:
        approved, link, latest_build, latest_state = await _fetch_from_asc()
        synced_at = datetime.now(UTC)
        fresh = _snapshot(
            configured=True,
            approved_build=approved,
            public_link=link,
            last_sync_at=synced_at,
            last_error=None,
            from_cache=False,
            latest_build=latest_build,
            latest_build_state=latest_state,
        )
        _cache = fresh
        _cache_expires_at = now + _CACHE_TTL_SECONDS
        if approved:
            _last_good = fresh
        elif _last_good is not None:
            # 本次没拉到过审构建：保留上次过审构建号，避免构建失效后丢回退值
            _last_good = AscTestFlightSnapshot(
                configured=True,
                approved_build=_last_good.approved_build,
                public_link=link or _last_good.public_link,
                last_sync_at=synced_at,
                last_error=None,
                from_cache=False,
                latest_build=latest_build or _last_good.latest_build,
                latest_build_state=latest_state or _last_good.latest_build_state,
            )
        elif link:
            _last_good = fresh
        return fresh
    except Exception as exc:
        logger.warning("ASC TestFlight sync failed: %s", exc, exc_info=True)
        err = str(exc)[:500]
        if _last_good is not None:
            stale = AscTestFlightSnapshot(
                configured=True,
                approved_build=_last_good.approved_build,
                public_link=_last_good.public_link,
                last_sync_at=_last_good.last_sync_at,
                last_error=err,
                from_cache=True,
                latest_build=_last_good.latest_build,
                latest_build_state=_last_good.latest_build_state,
            )
            _cache = stale
            _cache_expires_at = now + 60
            return stale
        failed = _snapshot(
            configured=True,
            approved_build=None,
            public_link=None,
            last_sync_at=None,
            last_error=err,
            from_cache=False,
        )
        _cache = failed
        _cache_expires_at = now + 60
        return failed


def reset_asc_cache_for_tests() -> None:
    """仅测试用：清空内存缓存。"""
    global _cache, _cache_expires_at, _last_good
    _cache = None
    _cache_expires_at = 0.0
    _last_good = None