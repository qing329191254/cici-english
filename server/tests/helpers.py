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

_CHOICE_KINDS = ("meaningChoice", "zhToEn", "listenMeaning")
_SPELL_KINDS = ("spelling", "exampleSpelling")


async def pass_homework(
    client: AsyncClient,
    token: str,
    homework: dict[str, Any] | int,
) -> dict[str, Any]:
    """按作业开放模式提交刚好够过关的练习结果。"""
    hw_id = int(homework if isinstance(homework, int) else homework["id"])
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    assert listed.status_code == 200, listed.text
    homework = next(row for row in listed.json() if row["id"] == hw_id)
    modes = list(homework.get("allowed_modes") or [])
    words = list(homework.get("words") or [])
    choice_kind = next((k for k in _CHOICE_KINDS if k in modes), None)
    spell_kind = next((k for k in _SPELL_KINDS if k in modes), None)
    need_speak = "speak" in modes
    cards_only = "cards" in modes and choice_kind is None and spell_kind is None and not need_speak
    last: dict[str, Any] = homework
    for word in words:
        en = word["en"] if isinstance(word, dict) else str(word)
        payloads: list[dict[str, Any]] = []
        if cards_only or "cards" in modes:
            payloads.append({"word": en, "kind": "cards"})
        if choice_kind is not None:
            payloads.append({"word": en, "kind": choice_kind, "correct": True})
        if spell_kind is not None:
            payloads.append({"word": en, "kind": spell_kind, "correct": True})
        for body in payloads:
            resp = await client.post(
                f"{API}/homework/{hw_id}/word-progress",
                headers=auth_headers(token),
                json=body,
            )
            assert resp.status_code == 200, resp.text
            last = resp.json()
        if need_speak:
            last = await eval_homework_speak(client, token, hw_id, en, score=90)
    return last


async def eval_homework_speak(
    client: AsyncClient,
    token: str,
    homework_id: int,
    word: str,
    *,
    score: int = 90,
) -> dict[str, Any]:
    """走服务端评测给作业跟读记分。pytest 里口语评测被替换，音频前缀 SCORE: 表示分数。"""
    safe = max(0, min(100, int(score)))
    audio = f"SCORE:{safe:03d}".encode("ascii") + b"\x00" * 64
    resp = await client.post(
        f"{API}/speech/evaluate",
        headers=auth_headers(token),
        data={
            "ref_text": word,
            "homework_id": str(homework_id),
            "word": word,
        },
        files={"audio": ("audio.wav", audio, "audio/wav")},
    )
    assert resp.status_code == 200, resp.text
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    assert listed.status_code == 200, listed.text
    return next(row for row in listed.json() if row["id"] == homework_id)
