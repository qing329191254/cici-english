from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field


AppPlatform = Literal["android", "ios"]
UpdateKind = Literal["none", "optional", "forced"]
CompareBy = Literal["version", "build"]


class AppReleaseOut(BaseModel):
    platform: AppPlatform
    compare_by: CompareBy
    latest_version: str
    min_version: str
    download_url: str
    title: str
    changelog: str
    enabled: bool
    updated_at: datetime | None = None
    # iOS：App Store Connect 同步状态（安卓为空）
    asc_configured: bool | None = None
    asc_latest_approved_build: str | None = None
    asc_public_link: str | None = None
    asc_last_sync_at: datetime | None = None
    asc_last_error: str | None = None
    # 最新上传构建号及其 Beta 审核状态（原始 externalBuildState）
    asc_latest_build: str | None = None
    asc_latest_build_state: str | None = None
    ios_force_update: bool | None = None


class AppReleaseUpdate(BaseModel):
    latest_version: str = Field(default="", max_length=32)
    min_version: str = Field(default="", max_length=32)
    download_url: str = Field(default="", max_length=1024)
    title: str = Field(default="发现新版本", min_length=1, max_length=64)
    changelog: str = Field(default="", max_length=4000)
    enabled: bool = False


class AppVersionCheckOut(BaseModel):
    update: UpdateKind
    platform: AppPlatform
    compare_by: CompareBy
    latest_version: str
    min_version: str
    title: str
    changelog: str
    download_url: str


class AppDownloadLinkOut(BaseModel):
    platform: AppPlatform
    version: str
    download_url: str
    available: bool


class AppDownloadLinksOut(BaseModel):
    android: AppDownloadLinkOut
    ios: AppDownloadLinkOut
