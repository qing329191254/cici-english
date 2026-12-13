"""运营配置：版本比较、协议读取、账号删除后不能再登录。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, create_user, login


async def test_app_version_forced_optional_none_after_admin_save(
    client: AsyncClient,
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    original = await client.get(f"{API}/admin/app-releases", headers=headers)
    assert original.status_code == 200, original.text
    android = next(row for row in original.json() if row["platform"] == "android")

    saved = await client.put(
        f"{API}/admin/app-releases/android",
        headers=headers,
        json={
            "latest_version": "2.0.0",
            "min_version": "1.5.0",
            "download_url": "https://example.test/cici.apk",
            "title": "pytest-update",
            "changelog": "delivery",
            "enabled": True,
        },
    )
    assert saved.status_code == 200, saved.text
    assert saved.json()["latest_version"] == "2.0.0"

    forced = await client.get(
        f"{API}/app/version", params={"platform": "android", "current": "1.0.0"}
    )
    assert forced.status_code == 200, forced.text
    assert forced.json()["update"] == "forced"

    optional = await client.get(
        f"{API}/app/version", params={"platform": "android", "current": "1.6.0"}
    )
    assert optional.json()["update"] == "optional"

    none = await client.get(
        f"{API}/app/version", params={"platform": "android", "current": "2.0.0"}
    )
    assert none.json()["update"] == "none"

    student = await login(client, "1001")
    forbidden = await client.put(
        f"{API}/admin/app-releases/android",
        headers=auth_headers(student["access_token"]),
        json={
            "latest_version": "9.9.9",
            "min_version": "9.9.9",
            "download_url": "https://example.test/x.apk",
            "enabled": True,
        },
    )
    assert forbidden.status_code == 403, forbidden.text

    restored = await client.put(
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
    assert restored.status_code == 200, restored.text


async def test_invalid_app_platform_is_400(client: AsyncClient) -> None:
    resp = await client.get(
        f"{API}/app/version", params={"platform": "windows", "current": "1.0.0"}
    )
    assert resp.status_code == 400, resp.text


async def test_legal_docs_readable_by_admin_not_student(client: AsyncClient) -> None:
    admin = await admin_login(client)
    listed = await client.get(
        f"{API}/admin/legal", headers=auth_headers(admin["access_token"])
    )
    assert listed.status_code == 200, listed.text
    slugs = {row["slug"] for row in listed.json()}
    assert "user-agreement" in slugs
    assert "privacy-policy" in slugs
    detail = await client.get(
        f"{API}/admin/legal/user-agreement",
        headers=auth_headers(admin["access_token"]),
    )
    assert detail.status_code == 200, detail.text
    assert detail.json()["title"]
    assert detail.json()["body"]

    student = await login(client, "1001")
    forbidden = await client.get(
        f"{API}/admin/legal",
        headers=auth_headers(student["access_token"]),
    )
    assert forbidden.status_code == 403, forbidden.text


async def test_deleted_user_cannot_login_or_use_old_token(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-delete-me")
    token = student["access_token"]
    admin = await admin_login(client)
    deleted = await client.delete(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text

    stale = await client.get(f"{API}/auth/me", headers=auth_headers(token))
    assert stale.status_code == 401, stale.text

    again = await client.post(
        f"{API}/auth/login",
        json={"username": student["username"], "password": "123456"},
    )
    assert again.status_code == 401, again.text

    listed = await client.get(
        f"{API}/admin/users",
        headers=auth_headers(admin["access_token"]),
        params={"keyword": student["username"]},
    )
    assert all(row["username"] != student["username"] for row in listed.json())
