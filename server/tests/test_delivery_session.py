"""登录会话、角色隔离、在线状态 TTL、改密作废。"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone

from httpx import AsyncClient
from sqlalchemy import select

from app.db.models import User
from app.db.session import AsyncSessionLocal
from tests.helpers import API, admin_login, auth_headers, create_user, login


async def test_login_unknown_user_is_401(client: AsyncClient) -> None:
    resp = await client.post(
        f"{API}/auth/login",
        json={"username": "19980000000", "password": "123456"},
    )
    assert resp.status_code == 401, resp.text
    assert "手机号或密码错误" in resp.json()["detail"]


async def test_disabled_account_old_token_is_rejected(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-disable-token")
    token = student["access_token"]
    me = await client.get(f"{API}/auth/me", headers=auth_headers(token))
    assert me.status_code == 200, me.text

    admin = await admin_login(client)
    disabled = await client.patch(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
        json={"is_active": False},
    )
    assert disabled.status_code == 200, disabled.text

    stale = await client.get(f"{API}/auth/me", headers=auth_headers(token))
    assert stale.status_code == 401, stale.text
    assert "登录已失效" in stale.json()["detail"]


async def test_change_password_invalidates_current_token(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-change-pw")
    old_token = student["access_token"]
    changed = await client.post(
        f"{API}/auth/change-password",
        headers=auth_headers(old_token),
        json={"old_password": "123456", "new_password": "654321"},
    )
    assert changed.status_code == 200, changed.text
    assert changed.json()["ok"] is True

    stale = await client.get(f"{API}/auth/me", headers=auth_headers(old_token))
    assert stale.status_code == 401, stale.text
    assert stale.json()["detail"] == "密码已修改，请用新密码重新登录"

    old_login = await client.post(
        f"{API}/auth/login",
        json={"username": student["username"], "password": "123456"},
    )
    assert old_login.status_code == 401, old_login.text

    fresh = await login(client, student["username"], password="654321")
    me = await client.get(f"{API}/auth/me", headers=auth_headers(fresh["access_token"]))
    assert me.status_code == 200, me.text
    assert me.json()["username"] == student["username"]


async def test_teacher_single_device_login_kicks_old_token(client: AsyncClient) -> None:
    teacher = await create_user(client, role="teacher", nickname="pytest-teacher-kick")
    first = teacher["access_token"]
    second = await login(client, teacher["username"])
    old = await client.get(f"{API}/auth/me", headers=auth_headers(first))
    assert old.status_code == 401, old.text
    assert "其他设备" in old.json()["detail"]
    new = await client.get(
        f"{API}/auth/me", headers=auth_headers(second["access_token"])
    )
    assert new.status_code == 200, new.text


async def test_student_cannot_read_another_students_orders(client: AsyncClient) -> None:
    buyer = await create_user(client, nickname="pytest-buyer")
    other = await create_user(client, nickname="pytest-other-orders")
    from tests.helpers import fund_student

    await fund_student(
        client, user_id=buyer["id"], delta=500, title="pytest-order-isolation-fund"
    )
    gifts = await client.get(
        f"{API}/mall/gifts", headers=auth_headers(buyer["access_token"])
    )
    assert gifts.status_code == 200, gifts.text
    gift = next(row for row in gifts.json() if row["slug"] == "stationery")
    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=auth_headers(buyer["access_token"]),
        json={"gift_id": gift["id"]},
    )
    assert redeem.status_code == 201, redeem.text
    order_id = redeem.json()["id"]

    mine = await client.get(
        f"{API}/mall/orders", headers=auth_headers(buyer["access_token"])
    )
    assert any(row["id"] == order_id for row in mine.json()["items"])

    leaked = await client.get(
        f"{API}/mall/orders", headers=auth_headers(other["access_token"])
    )
    assert leaked.status_code == 200, leaked.text
    assert all(row["id"] != order_id for row in leaked.json()["items"])


async def test_presence_heartbeat_visible_in_directory_then_offline(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-presence")
    teacher = await login(client, "2001")
    beat = await client.post(
        f"{API}/presence/heartbeat",
        headers=auth_headers(student["access_token"]),
        json={"status": "studying"},
    )
    assert beat.status_code == 200, beat.text
    assert beat.json()["status"] == "studying"

    directory = await client.get(
        f"{API}/users/directory",
        headers=auth_headers(teacher["access_token"]),
    )
    assert directory.status_code == 200, directory.text
    row = next(item for item in directory.json() if item["id"] == student["id"])
    assert row["status"] == "studying"

    async with AsyncSessionLocal() as db:
        user = (
            await db.execute(select(User).where(User.id == student["id"]))
        ).scalar_one()
        user.last_seen_at = datetime.now(timezone.utc) - timedelta(seconds=61)
        await db.commit()

    directory_after = await client.get(
        f"{API}/users/directory",
        headers=auth_headers(teacher["access_token"]),
    )
    expired = next(
        item for item in directory_after.json() if item["id"] == student["id"]
    )
    assert expired["status"] == "offline"


async def test_directory_requires_login(client: AsyncClient) -> None:
    resp = await client.get(f"{API}/users/directory")
    assert resp.status_code == 401, resp.text


async def test_profile_nickname_roundtrip_and_self_delete(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-profile-old")
    patched = await client.patch(
        f"{API}/auth/me",
        headers=auth_headers(student["access_token"]),
        json={"nickname": "pytest-profile-new", "class_name": "验收班"},
    )
    assert patched.status_code == 200, patched.text
    assert patched.json()["nickname"] == "pytest-profile-new"
    assert patched.json()["class_name"] == "验收班"

    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["nickname"] == "pytest-profile-new"
    assert me.json()["class_name"] == "验收班"

    wrong = await client.post(
        f"{API}/auth/delete-account",
        headers=auth_headers(student["access_token"]),
        json={"password": "wrong-pass"},
    )
    assert wrong.status_code == 400, wrong.text
    still = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert still.status_code == 200, still.text

    deleted = await client.post(
        f"{API}/auth/delete-account",
        headers=auth_headers(student["access_token"]),
        json={"password": "123456"},
    )
    assert deleted.status_code == 200, deleted.text
    stale = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert stale.status_code == 401, stale.text
    relogin = await client.post(
        f"{API}/auth/login",
        json={"username": student["username"], "password": "123456"},
    )
    assert relogin.status_code == 401, relogin.text


async def test_admin_cannot_self_delete(client: AsyncClient) -> None:
    admin = await admin_login(client)
    resp = await client.post(
        f"{API}/auth/delete-account",
        headers=auth_headers(admin["access_token"]),
        json={"password": "test-only-pass"},
    )
    assert resp.status_code == 403, resp.text
    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(admin["access_token"])
    )
    assert me.status_code == 200, me.text
