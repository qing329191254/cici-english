"""iOS 发版：合并 ASC 与数据库中的运营配置。"""

from __future__ import annotations

from dataclasses import dataclass

from app.db.models import AppReleaseConfig
from app.services.asc_testflight import (
    AscTestFlightSnapshot,
    get_asc_testflight_snapshot,
    ios_force_enabled,
)
from app.services.app_version import resolve_update


@dataclass(frozen=True)
class IosEffectiveRelease:
    latest_version: str
    min_version: str
    download_url: str
    asc: AscTestFlightSnapshot


async def effective_ios_release(row: AppReleaseConfig) -> IosEffectiveRelease:
    asc = await get_asc_testflight_snapshot()
    stored_latest = (row.latest_version or "1").strip()
    stored_url = (row.download_url or "").strip()

    latest = (asc.approved_build or "").strip() or stored_latest
    download = (asc.public_link or "").strip() or stored_url
    forced = ios_force_enabled(row.min_version, row.latest_version)
    minimum = latest if forced else "0"

    return IosEffectiveRelease(
        latest_version=latest,
        min_version=minimum,
        download_url=download,
        asc=asc,
    )


async def resolve_ios_update(
    row: AppReleaseConfig,
    current: str,
) -> tuple[str, IosEffectiveRelease]:
    eff = await effective_ios_release(row)
    kind = resolve_update(
        current=current,
        latest=eff.latest_version,
        minimum=eff.min_version,
        enabled=row.enabled,
        download_url=eff.download_url,
        compare_by="build",
    )
    return kind, eff