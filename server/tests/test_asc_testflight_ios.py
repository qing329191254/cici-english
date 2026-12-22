"""iOS TestFlight：ASC 同步、版本比较、强制/可选、回退与缓存。"""

from __future__ import annotations

from typing import Any

import pytest
from httpx import AsyncClient

from app.core.config import settings
from app.services import asc_testflight
from app.services.asc_testflight import IOS_FORCE_MIN_MARKER, reset_asc_cache_for_tests
from tests.helpers import API, admin_login, auth_headers


def _builds_payload() -> dict[str, Any]:
    """20 已过审，25 待审，18 被拒，30 未包含（仅 10 条内最高过审为 20）。"""
    return {
        "data": [
            {
                "type": "builds",
                "id": "b25",
                "attributes": {"version": "25", "expired": False},
                "relationships": {
                    "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d25"}}
                },
            },
            {
                "type": "builds",
                "id": "b20",
                "attributes": {"version": "20", "expired": False},
                "relationships": {
                    "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d20"}}
                },
            },
            {
                "type": "builds",
                "id": "b22",
                "attributes": {"version": "22", "expired": True},
                "relationships": {
                    "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d22"}}
                },
            },
            {
                "type": "builds",
                "id": "b18",
                "attributes": {"version": "18", "expired": False},
                "relationships": {
                    "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d18"}}
                },
            },
        ],
        "included": [
            {"type": "buildBetaDetails", "id": "d25", "attributes": {"externalBuildState": "WAITING_FOR_BETA_REVIEW"}},
            {"type": "buildBetaDetails", "id": "d20", "attributes": {"externalBuildState": "IN_BETA_TESTING"}},
            {"type": "buildBetaDetails", "id": "d22", "attributes": {"externalBuildState": "IN_BETA_TESTING"}},
            {"type": "buildBetaDetails", "id": "d18", "attributes": {"externalBuildState": "BETA_REJECTED"}},
        ],
    }


def _groups_payload() -> dict[str, Any]:
    return {
        "data": [
            {
                "type": "betaGroups",
                "id": "g1",
                "attributes": {
                    "isInternalGroup": True,
                    "publicLinkEnabled": False,
                    "publicLink": "",
                },
            },
            {
                "type": "betaGroups",
                "id": "g2",
                "attributes": {
                    "isInternalGroup": False,
                    "publicLinkEnabled": True,
                    "publicLink": "https://testflight.apple.com/join/pytest",
                },
            },
        ]
    }


@pytest.fixture
def asc_env(monkeypatch: pytest.MonkeyPatch, tmp_path) -> None:
    reset_asc_cache_for_tests()
    key_file = tmp_path / "AuthKey.p8"
    key_file.write_text("fake-key", encoding="utf-8")
    monkeypatch.setattr(settings, "asc_issuer_id", "issuer-test")
    monkeypatch.setattr(settings, "asc_key_id", "KEY123")
    monkeypatch.setattr(settings, "asc_private_key_path", str(key_file))
    monkeypatch.setattr(settings, "asc_app_id", "6850539271")
    monkeypatch.setattr(asc_testflight, "_make_jwt", lambda: "jwt-test")


async def _save_ios(
    client: AsyncClient,
    headers: dict,
    *,
    enabled: bool = True,
    force: bool = False,
    fallback_url: str = "",
) -> dict:
    resp = await client.put(
        f"{API}/admin/app-releases/ios",
        headers=headers,
        json={
            "latest_version": "99",
            "min_version": IOS_FORCE_MIN_MARKER if force else "0",
            "download_url": fallback_url,
            "title": "iOS pytest",
            "changelog": "notes",
            "enabled": enabled,
        },
    )
    assert resp.status_code == 200, resp.text
    return resp.json()


@pytest.mark.usefixtures("asc_env")
async def test_picks_highest_in_beta_testing_build(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    async def fake_fetch():
        return "20", "https://testflight.apple.com/join/pytest", "25", "WAITING_FOR_BETA_REVIEW"

    monkeypatch.setattr(asc_testflight, "_fetch_from_asc", fake_fetch)
    reset_asc_cache_for_tests()

    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    saved = await _save_ios(client, headers, force=False)
    assert saved["asc_configured"] is True
    assert saved["asc_latest_approved_build"] == "20"
    assert saved["asc_latest_build"] == "25"
    assert saved["asc_latest_build_state"] == "WAITING_FOR_BETA_REVIEW"
    assert saved["latest_version"] == "20"
    assert saved["download_url"] == "https://testflight.apple.com/join/pytest"

    optional = await client.get(f"{API}/app/version", params={"platform": "ios", "current": "15"})
    assert optional.status_code == 200
    assert optional.json()["update"] == "optional"
    assert optional.json()["latest_version"] == "20"

    none = await client.get(f"{API}/app/version", params={"platform": "ios", "current": "20"})
    assert none.json()["update"] == "none"


@pytest.mark.usefixtures("asc_env")
async def test_forced_vs_optional_ios(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    async def _async_return():
        return "20", "https://testflight.apple.com/join/pytest", "25", "WAITING_FOR_BETA_REVIEW"

    monkeypatch.setattr(asc_testflight, "_fetch_from_asc", _async_return)
    reset_asc_cache_for_tests()

    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    await _save_ios(client, headers, force=True)

    forced = await client.get(f"{API}/app/version", params={"platform": "ios", "current": "19"})
    assert forced.json()["update"] == "forced"
    assert forced.json()["min_version"] == "20"

    await _save_ios(client, headers, force=False)
    optional = await client.get(f"{API}/app/version", params={"platform": "ios", "current": "19"})
    assert optional.json()["update"] == "optional"
    assert optional.json()["min_version"] == "0"


async def test_ios_falls_back_to_stored_when_asc_not_configured(client: AsyncClient) -> None:
    reset_asc_cache_for_tests()
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])

    saved = await client.put(
        f"{API}/admin/app-releases/ios",
        headers=headers,
        json={
            "latest_version": "12",
            "min_version": "12",
            "download_url": "https://testflight.apple.com/join/manual",
            "title": "t",
            "changelog": "c",
            "enabled": True,
        },
    )
    assert saved.status_code == 200, saved.text

    check = await client.get(f"{API}/app/version", params={"platform": "ios", "current": "10"})
    body = check.json()
    assert body["latest_version"] == "12"
    assert body["update"] == "forced"
    assert body["download_url"] == "https://testflight.apple.com/join/manual"


@pytest.mark.usefixtures("asc_env")
async def test_stale_cache_on_asc_error(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    calls = {"n": 0}

    async def flaky_fetch():
        calls["n"] += 1
        if calls["n"] == 1:
            return "20", "https://testflight.apple.com/join/pytest", "25", "WAITING_FOR_BETA_REVIEW"
        raise RuntimeError("asc down")

    monkeypatch.setattr(asc_testflight, "_fetch_from_asc", flaky_fetch)
    reset_asc_cache_for_tests()

    snap1 = await asc_testflight.get_asc_testflight_snapshot()
    assert snap1.approved_build == "20"
    assert snap1.latest_build == "25"
    assert snap1.latest_build_state == "WAITING_FOR_BETA_REVIEW"

    monkeypatch.setattr(asc_testflight, "_cache_expires_at", 0.0)
    snap2 = await asc_testflight.get_asc_testflight_snapshot()
    assert snap2.approved_build == "20"
    assert snap2.latest_build == "25"
    assert snap2.latest_build_state == "WAITING_FOR_BETA_REVIEW"
    assert snap2.from_cache is True
    assert snap2.last_error


def test_pick_approved_build_unit() -> None:
    assert asc_testflight._pick_approved_build(_builds_payload()) == "20"


def test_pick_latest_build_unit() -> None:
    version, state = asc_testflight._pick_latest_build(_builds_payload())
    assert version == "25"
    assert state == "WAITING_FOR_BETA_REVIEW"

    # 最新构建已失效且没有 betaDetail 状态时，标为 EXPIRED
    payload = _builds_payload()
    payload["data"][0]["attributes"]["expired"] = True
    payload["included"] = [
        item for item in payload["included"] if item["id"] != "d25"
    ]
    version, state = asc_testflight._pick_latest_build(payload)
    assert version == "25"
    assert state == "EXPIRED"


@pytest.mark.usefixtures("asc_env")
async def test_manual_asc_refresh(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    """手动刷新绕过缓存：状态从等待审核变为审核中。"""
    calls = {"n": 0}

    async def fetch():
        calls["n"] += 1
        state = "WAITING_FOR_BETA_REVIEW" if calls["n"] == 1 else "IN_BETA_REVIEW"
        return None, "https://testflight.apple.com/join/pytest", "25", state

    monkeypatch.setattr(asc_testflight, "_fetch_from_asc", fetch)
    reset_asc_cache_for_tests()

    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    first = await client.get(f"{API}/admin/app-releases", headers=headers)
    ios = next(r for r in first.json() if r["platform"] == "ios")
    assert ios["asc_latest_build"] == "25"
    assert ios["asc_latest_build_state"] == "WAITING_FOR_BETA_REVIEW"
    assert ios["asc_latest_approved_build"] is None

    resp = await client.post(f"{API}/admin/app-releases/ios/asc-refresh", headers=headers)
    assert resp.status_code == 200, resp.text
    assert resp.json()["asc_latest_build_state"] == "IN_BETA_REVIEW"


async def test_android_unchanged_with_asc_configured(
    client: AsyncClient, asc_env: None, monkeypatch: pytest.MonkeyPatch
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    original = await client.get(f"{API}/admin/app-releases", headers=headers)
    android = next(r for r in original.json() if r["platform"] == "android")

    saved = await client.put(
        f"{API}/admin/app-releases/android",
        headers=headers,
        json={
            "latest_version": "3.0.0",
            "min_version": "2.0.0",
            "download_url": "https://example.test/a.apk",
            "title": "a",
            "changelog": "c",
            "enabled": True,
        },
    )
    assert saved.status_code == 200
    assert "asc_configured" not in saved.json() or saved.json().get("asc_configured") is None

    v = await client.get(f"{API}/app/version", params={"platform": "android", "current": "1.0.0"})
    assert v.json()["update"] == "forced"

    await client.put(
        f"{API}/admin/app-releases/android",
        headers=headers,
        json={
            "latest_version": android["latest_version"],
            "min_version": android["min_version"],
            "download_url": android["download_url"],
            "title": android["title"],
            "changelog": android["changelog"],
            "enabled": android["enabled"],
        },
    )