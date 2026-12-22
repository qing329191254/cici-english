"""安卓安装包下载：OSS 备案域名直连 / ECS 本地回退 / 上传同步失败兜底。"""

from __future__ import annotations

from pathlib import Path
from urllib.parse import parse_qs, urlparse

import pytest
from httpx import AsyncClient

from app.api.routes import app_release
from app.core import oss
from app.core.config import settings
from tests.helpers import API, admin_login, auth_headers

APK_BYTES = b"PK\x03\x04" + b"fake-apk-body" * 64


@pytest.fixture
def apk_env(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> dict:
    """APK 落到临时目录；伪造 OSS，不碰真实云和本机 data/apk。"""
    monkeypatch.setattr(app_release, "_APK_RELATIVE_PATH", tmp_path / "cici-android.apk")
    state: dict = {"uploaded": [], "deleted": [], "exists": True, "upload_fail": False}

    def fake_upload(key, fileobj, content_type=None):
        if state["upload_fail"]:
            raise RuntimeError("oss down")
        state["uploaded"].append((key, fileobj.read()))
        return key

    monkeypatch.setattr(oss, "download_domain_enabled", lambda: state.get("domain", True))
    monkeypatch.setattr(oss, "upload_fileobj", fake_upload)
    monkeypatch.setattr(oss, "object_exists", lambda key: state["exists"])
    monkeypatch.setattr(oss, "delete_object", lambda key: state["deleted"].append(key))
    monkeypatch.setattr(
        oss,
        "sign_download_url",
        lambda key, *, filename, content_type, expires=3600: f"https://dl.example.test/{key}?sig=x",
    )
    return state


async def _upload(client: AsyncClient, headers: dict) -> None:
    resp = await client.post(
        f"{API}/admin/app-releases/android/apk",
        headers=headers,
        files={"file": ("app.apk", APK_BYTES, "application/vnd.android.package-archive")},
    )
    assert resp.status_code == 200, resp.text


async def test_download_redirects_to_oss_domain(client: AsyncClient, apk_env: dict) -> None:
    admin = await admin_login(client)
    await _upload(client, auth_headers(admin["access_token"]))

    assert len(apk_env["uploaded"]) == 1
    key, body = apk_env["uploaded"][0]
    assert key.endswith(".apk") and "/apk/" in f"/{key}"
    assert body == APK_BYTES

    resp = await client.get(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 302, resp.text
    assert resp.headers["location"] == f"https://dl.example.test/{key}?sig=x"
    assert resp.headers["cache-control"] == "no-store"


async def test_head_request_is_supported(client: AsyncClient, apk_env: dict) -> None:
    """下载管理器 / 浏览器可能先发 HEAD；原先由 Nginx 兜底，现在必须由后端支持。"""
    admin = await admin_login(client)
    await _upload(client, auth_headers(admin["access_token"]))

    resp = await client.head(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 302, resp.text

    apk_env["exists"] = False
    resp = await client.head(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 200, resp.text


async def test_download_falls_back_to_ecs_when_object_missing(
    client: AsyncClient, apk_env: dict
) -> None:
    admin = await admin_login(client)
    await _upload(client, auth_headers(admin["access_token"]))
    apk_env["exists"] = False

    resp = await client.get(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 200, resp.text
    assert resp.content == APK_BYTES


async def test_download_serves_local_when_domain_not_configured(
    client: AsyncClient, apk_env: dict
) -> None:
    apk_env["domain"] = False
    admin = await admin_login(client)
    await _upload(client, auth_headers(admin["access_token"]))

    assert apk_env["uploaded"] == []
    resp = await client.get(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 200, resp.text
    assert resp.content == APK_BYTES


async def test_upload_still_succeeds_when_oss_sync_fails(
    client: AsyncClient, apk_env: dict
) -> None:
    apk_env["upload_fail"] = True
    admin = await admin_login(client)
    await _upload(client, auth_headers(admin["access_token"]))

    resp = await client.get(f"{API}/app/android-apk", follow_redirects=False)
    assert resp.status_code == 200, resp.text
    assert resp.content == APK_BYTES


async def test_reupload_same_apk_does_not_delete_current_oss_object(
    client: AsyncClient, apk_env: dict
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    await _upload(client, headers)
    await _upload(client, headers)

    keys = {k for k, _ in apk_env["uploaded"]}
    assert len(keys) == 1
    assert apk_env["deleted"] == []


def test_sign_download_url_uses_custom_domain(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(settings, "oss_access_key_id", "test-ak")
    monkeypatch.setattr(settings, "oss_access_key_secret", "test-sk")
    monkeypatch.setattr(settings, "oss_download_domain", "https://dl.example.test")

    url = oss.sign_download_url(
        "cici/apk/cici-android-abc.apk",
        filename="cici-1.0.2.apk",
        content_type="application/vnd.android.package-archive",
    )
    parsed = urlparse(url)
    assert parsed.scheme == "https"
    assert parsed.netloc == "dl.example.test"
    assert parsed.path.endswith("/cici/apk/cici-android-abc.apk")
    query = parse_qs(parsed.query)
    assert "attachment" in query["response-content-disposition"][0]
    assert query["response-content-type"] == ["application/vnd.android.package-archive"]


def test_download_domain_disabled_by_default(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(settings, "oss_access_key_id", "ak")
    monkeypatch.setattr(settings, "oss_access_key_secret", "sk")
    monkeypatch.setattr(settings, "oss_download_domain", "")
    assert oss.download_domain_enabled() is False
