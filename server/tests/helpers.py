from __future__ import annotations

import uuid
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


def unique_username(prefix: str = "1998") -> str:
    return f"{prefix}{uuid.uuid4().hex[:8]}"


async def admin_login(client: AsyncClient) -> dict[str, Any]:
    return await login(client, "admin", password="test-only-pass")


async def create_user(
    client: AsyncClient,
    *,
    role: str = "student",
    nickname: str | None = None,
    password: str = "123456",
    username: str | None = None,
) -> dict[str, Any]:
    admin = await admin_login(client)
    name = username or unique_username("1998" if role == "student" else "1997")
    created = await client.post(
        f"{API}/admin/users",
        headers=auth_headers(admin["access_token"]),
        json={
            "username": name,
            "password": password,
            "role": role,
            "nickname": nickname or f"pytest-{role}-{name[-4:]}",
        },
    )
    assert created.status_code == 201, created.text
    body = created.json()
    session = await login(client, name, password=password)
    session["username"] = name
    session["password"] = password
    session["id"] = body["id"]
    return session


async def fund_student(
    client: AsyncClient,
    *,
    user_id: int,
    delta: int,
    title: str,
) -> int:
    admin = await admin_login(client)
    resp = await client.post(
        f"{API}/admin/points/adjust",
        headers=auth_headers(admin["access_token"]),
        json={"user_id": user_id, "delta": delta, "title": title},
    )
    assert resp.status_code == 200, resp.text
    return int(resp.json()["points"])


MATCH_WORDS = [
    {"id": f"m{i}", "en": en, "zh": zh, "kind": "word"}
    for i, (en, zh) in enumerate(
        [
            ("music", "音乐"),
            ("orange", "橙子"),
            ("run", "跑步"),
            ("jump", "跳"),
            ("apple", "苹果"),
            ("book", "书"),
        ]
    )
]

BLAST_WORDS = MATCH_WORDS + [
    {"id": "m6", "en": "cat", "zh": "猫", "kind": "word"},
    {"id": "m7", "en": "dog", "zh": "狗", "kind": "word"},
]
