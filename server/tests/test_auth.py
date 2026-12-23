from httpx import AsyncClient

from tests.helpers import API, auth_headers, create_user, login


async def test_reset_password_needs_explicit_password_and_user_can_change_it(
    client: AsyncClient,
) -> None:
    student = await create_user(client)
    admin = await login(client, "admin", password="test-only-pass")
    url = f"{API}/admin/users/{student['id']}/reset-password"
    headers = auth_headers(admin["access_token"])

    missing = await client.post(url, headers=headers)
    assert missing.status_code == 422

    reset = await client.post(url, headers=headers, json={"password": "k7m2p9qx"})
    assert reset.status_code == 200, reset.text
    session = await login(client, student["username"], password="k7m2p9qx")

    changed = await client.post(
        f"{API}/auth/change-password",
        headers=auth_headers(session["access_token"]),
        json={"old_password": "k7m2p9qx", "new_password": "mine2468"},
    )
    assert changed.status_code == 200, changed.text
    await login(client, student["username"], password="mine2468")


async def test_admin_reset_password_kicks_existing_session(client: AsyncClient) -> None:
    student = await create_user(client)
    old_headers = auth_headers(student["access_token"])
    assert (await client.get(f"{API}/auth/me", headers=old_headers)).status_code == 200

    admin = await login(client, "admin", password="test-only-pass")
    reset = await client.post(
        f"{API}/admin/users/{student['id']}/reset-password",
        headers=auth_headers(admin["access_token"]),
        json={"password": "r3set9xq"},
    )
    assert reset.status_code == 200, reset.text

    stale = await client.get(f"{API}/auth/me", headers=old_headers)
    assert stale.status_code == 401
    assert stale.json()["detail"] == "密码已被重置，请用新密码重新登录"
    fresh = await login(client, student["username"], password="r3set9xq")
    me = await client.get(f"{API}/auth/me", headers=auth_headers(fresh["access_token"]))
    assert me.status_code == 200


async def test_admin_edit_password_kicks_existing_session(client: AsyncClient) -> None:
    student = await create_user(client)
    old_headers = auth_headers(student["access_token"])

    admin = await login(client, "admin", password="test-only-pass")
    renamed = await client.patch(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
        json={"nickname": "只改昵称"},
    )
    assert renamed.status_code == 200, renamed.text
    assert (await client.get(f"{API}/auth/me", headers=old_headers)).status_code == 200

    edited = await client.patch(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
        json={"password": "ed1t7wq2"},
    )
    assert edited.status_code == 200, edited.text
    stale = await client.get(f"{API}/auth/me", headers=old_headers)
    assert stale.status_code == 401
    assert stale.json()["detail"] == "密码已被重置，请用新密码重新登录"


async def test_login_success(client: AsyncClient) -> None:
    data = await login(client, "1001")
    assert data["role"] == "student"
    assert data["user_id"] > 0
    assert data["nickname"]


async def test_login_wrong_password(client: AsyncClient) -> None:
    resp = await client.post(
        f"{API}/auth/login",
        json={"username": "1001", "password": "wrong-password"},
    )
    assert resp.status_code == 401


async def test_me_requires_auth(client: AsyncClient) -> None:
    resp = await client.get(f"{API}/auth/me")
    assert resp.status_code == 401


async def test_me_with_token(client: AsyncClient) -> None:
    data = await login(client, "1001")
    resp = await client.get(f"{API}/auth/me", headers=auth_headers(data["access_token"]))
    assert resp.status_code == 200
    me = resp.json()
    assert me["username"] == "1001"
    assert me["role"] == "student"


async def test_single_device_login_invalidates_old_token(client: AsyncClient) -> None:
    first = await login(client, "1001")
    old_token = first["access_token"]

    second = await login(client, "1001")
    new_token = second["access_token"]
    assert new_token != old_token

    old_resp = await client.get(f"{API}/auth/me", headers=auth_headers(old_token))
    assert old_resp.status_code == 401
    assert "其他设备" in old_resp.json()["detail"]

    new_resp = await client.get(f"{API}/auth/me", headers=auth_headers(new_token))
    assert new_resp.status_code == 200


async def test_admin_login_does_not_kick_previous_session(client: AsyncClient) -> None:
    first = await login(client, "admin", password="test-only-pass")
    second = await login(client, "admin", password="test-only-pass")

    old_resp = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(first["access_token"]),
    )
    new_resp = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(second["access_token"]),
    )
    assert old_resp.status_code == 200
    assert new_resp.status_code == 200
