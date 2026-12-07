from httpx import AsyncClient

from tests.helpers import API, auth_headers, login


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
    first = await login(client, "admin", password="admin123")
    second = await login(client, "admin", password="admin123")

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
