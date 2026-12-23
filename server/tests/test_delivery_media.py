"""上传鉴权、类型校验、媒体签名、云能力失败关闭。"""

from __future__ import annotations

from httpx import AsyncClient

from app.core import oss
from tests.helpers import API, auth_headers, login


async def test_avatar_upload_requires_login(client: AsyncClient) -> None:
    resp = await client.post(
        f"{API}/auth/avatar",
        files={"file": ("a.png", b"not-image", "image/png")},
    )
    assert resp.status_code == 401, resp.text


async def test_avatar_rejects_bad_type_or_fails_closed_without_oss(
    client: AsyncClient,
) -> None:
    student = await login(client, "1001")
    headers = auth_headers(student["access_token"])
    bad = await client.post(
        f"{API}/auth/avatar",
        headers=headers,
        files={"file": ("note.txt", b"hello", "text/plain")},
    )
    if not oss.is_configured():
        assert bad.status_code == 503, bad.text
        empty = await client.post(
            f"{API}/auth/avatar",
            headers=headers,
            files={"file": ("empty.png", b"", "image/png")},
        )
        assert empty.status_code == 503, empty.text
        return

    assert bad.status_code == 400, bad.text
    assert "仅支持" in bad.json()["detail"]
    empty = await client.post(
        f"{API}/auth/avatar",
        headers=headers,
        files={"file": ("empty.png", b"", "image/png")},
    )
    assert empty.status_code == 400, empty.text
    oversized = await client.post(
        f"{API}/auth/avatar",
        headers=headers,
        files={"file": ("big.png", b"\x89PNG" + b"0" * (2 * 1024 * 1024), "image/png")},
    )
    assert oversized.status_code == 400, oversized.text


async def test_gift_icon_upload_requires_admin(client: AsyncClient) -> None:
    student = await login(client, "1001")
    gifts = await client.get(
        f"{API}/admin/mall/gifts",
        headers=auth_headers((await login(client, "admin", password="test-only-pass"))["access_token"]),
    )
    gift_id = gifts.json()[0]["id"]
    resp = await client.post(
        f"{API}/admin/mall/gifts/{gift_id}/icon",
        headers=auth_headers(student["access_token"]),
        files={"file": ("a.png", b"xxxx", "image/png")},
    )
    assert resp.status_code == 403, resp.text


async def test_media_rejects_unsigned_or_illegal_key(client: AsyncClient) -> None:
    missing = await client.get(f"{API}/media/cici/users/avatars/demo.jpg")
    assert missing.status_code == 422, missing.text

    illegal = await client.get(
        f"{API}/media/not-allowed/secret.bin",
        params={"e": 9999999999, "s": "deadbeef"},
    )
    assert illegal.status_code == 404, illegal.text

    bad_sig = await client.get(
        f"{API}/media/cici/users/avatars/demo.jpg",
        params={"e": 9999999999, "s": "deadbeef"},
    )
    assert bad_sig.status_code in {403, 404}, bad_sig.text
    if bad_sig.status_code == 403:
        assert "链接无效" in bad_sig.json()["detail"]


async def test_speech_and_ai_unauthenticated_are_rejected(client: AsyncClient) -> None:
    for path in ("/ai/chat", "/speech/tts", "/speech/asr", "/speech/evaluate"):
        resp = await client.post(f"{API}{path}", json={"text": "hello"})
        assert resp.status_code == 401, f"{path} -> {resp.status_code} {resp.text}"
