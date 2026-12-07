from __future__ import annotations

from typing import Any

from httpx import AsyncClient

API = "/api/v1"


async def login(
    client: AsyncClient,
    username: str,
    password: str = "123456",
) -> dict[str, Any]:
    resp = await client.post(
        f"{API}/auth/login",
        json={"username": username, "password": password},
    )
    assert resp.status_code == 200, resp.text
    data = resp.json()
    assert data.get("access_token"), data
    return data


def auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}
