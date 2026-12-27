"""积分不足、库存、下架、核销对账。"""

from __future__ import annotations

from pathlib import Path

from httpx import AsyncClient
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from app.db.migrate import ensure_schema_patches
from tests.helpers import (
    API,
    admin_login,
    auth_headers,
    create_user,
    fund_student,
    login,
)


async def _create_gift(
    client: AsyncClient,
    *,
    title: str,
    cost: int,
    stock: int,
    enabled: bool = True,
) -> dict:
    admin = await admin_login(client)
    created = await client.post(
        f"{API}/admin/mall/gifts",
        headers=auth_headers(admin["access_token"]),
        json={
            "title": title,
            "cost": cost,
            "stock": stock,
            "enabled": enabled,
            "description": "delivery-test",
        },
    )
    assert created.status_code == 201, created.text
    return created.json()


async def test_redeem_disabled_or_missing_gift_fails(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mall-disabled")
    await fund_student(
        client, user_id=student["id"], delta=50, title="pytest-mall-disabled-fund"
    )
    gift = await _create_gift(
        client, title="pytest-disabled-gift", cost=10, stock=2, enabled=False
    )
    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=auth_headers(student["access_token"]),
        json={"gift_id": gift["id"]},
    )
    assert redeem.status_code == 404, redeem.text
    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["points"] == 50


async def test_redeem_zero_stock_does_not_deduct_points(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mall-stock0")
    await fund_student(
        client, user_id=student["id"], delta=80, title="pytest-mall-stock0-fund"
    )
    gift = await _create_gift(client, title="pytest-empty-stock", cost=10, stock=0)
    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=auth_headers(student["access_token"]),
        json={"gift_id": gift["id"]},
    )
    assert redeem.status_code == 400, redeem.text
    assert "库存不足" in redeem.json()["detail"]
    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["points"] == 80
    orders = await client.get(
        f"{API}/mall/orders", headers=auth_headers(student["access_token"])
    )
    assert orders.json()["items"] == []


async def test_redeem_then_admin_fulfill_visible_to_student(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mall-fulfill")
    await fund_student(
        client, user_id=student["id"], delta=40, title="pytest-mall-fulfill-fund"
    )
    gift = await _create_gift(client, title="pytest-fulfill-gift", cost=15, stock=3)
    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=auth_headers(student["access_token"]),
        json={"gift_id": gift["id"]},
    )
    assert redeem.status_code == 201, redeem.text
    order = redeem.json()
    assert order["status"] == "pending"
    assert order["cost"] == 15

    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["points"] == 25

    admin = await admin_login(client)
    admin_orders = await client.get(
        f"{API}/admin/mall/orders",
        headers=auth_headers(admin["access_token"]),
    )
    assert admin_orders.status_code == 200, admin_orders.text
    assert any(row["id"] == order["id"] and row["status"] == "pending" for row in admin_orders.json())

    gifts = await client.get(
        f"{API}/admin/mall/gifts",
        headers=auth_headers(admin["access_token"]),
    )
    stock_after = next(row["stock"] for row in gifts.json() if row["id"] == gift["id"])
    assert stock_after == 2

    student_verify = await client.post(
        f"{API}/admin/mall/orders/{order['id']}/verify",
        headers=auth_headers(student["access_token"]),
    )
    assert student_verify.status_code == 403, student_verify.text

    fulfilled = await client.post(
        f"{API}/admin/mall/orders/{order['id']}/verify",
        headers=auth_headers(admin["access_token"]),
    )
    assert fulfilled.status_code == 200, fulfilled.text
    assert fulfilled.json()["status"] == "verified"

    again = await client.post(
        f"{API}/admin/mall/orders/{order['id']}/verify",
        headers=auth_headers(admin["access_token"]),
    )
    assert again.status_code == 400, again.text
    assert "已发放" in again.json()["detail"]

    student_orders = await client.get(
        f"{API}/mall/orders", headers=auth_headers(student["access_token"])
    )
    mine = next(row for row in student_orders.json()["items"] if row["id"] == order["id"])
    assert mine["status"] == "verified"

    ledger = await client.get(
        f"{API}/points/ledger", headers=auth_headers(student["access_token"])
    )
    assert any(
        row["title"] == "兑换：pytest-fulfill-gift" and row["delta"] == -15
        for row in ledger.json()["items"]
    )


async def _redeem_pending(client: AsyncClient, nickname: str, gift_title: str) -> tuple[dict, dict, dict]:
    student = await create_user(client, nickname=nickname)
    await fund_student(client, user_id=student["id"], delta=30, title=f"{gift_title}-fund")
    gift = await _create_gift(client, title=gift_title, cost=10, stock=3)
    redeem = await client.post(
        f"{API}/mall/redeem",
        headers=auth_headers(student["access_token"]),
        json={"gift_id": gift["id"]},
    )
    assert redeem.status_code == 201, redeem.text
    return student, gift, redeem.json()


async def _assert_order_kept_for_deleted_student(
    client: AsyncClient, student: dict, gift: dict, order: dict, nickname: str
) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])
    rows = (await client.get(f"{API}/admin/mall/orders", headers=headers)).json()
    kept = next((row for row in rows if row["id"] == order["id"]), None)
    assert kept is not None, "学生删除后兑换订单不应消失"
    assert kept["status"] == "pending"
    assert kept["user_id"] is None
    assert kept["user_deleted"] is True
    assert kept["username"] == student["username"]
    assert kept["nickname"] == nickname

    gifts = (await client.get(f"{API}/admin/mall/gifts", headers=headers)).json()
    assert next(row["stock"] for row in gifts if row["id"] == gift["id"]) == 2

    newcomer = await create_user(client, nickname=f"{nickname}-next")
    mine = await client.get(
        f"{API}/mall/orders", headers=auth_headers(newcomer["access_token"])
    )
    assert all(row["id"] != order["id"] for row in mine.json()["items"])
    assert mine.json()["pending_count"] == 0

    fulfilled = await client.post(
        f"{API}/admin/mall/orders/{order['id']}/verify", headers=headers
    )
    assert fulfilled.status_code == 200, fulfilled.text
    assert fulfilled.json()["status"] == "verified"
    assert fulfilled.json()["username"] == student["username"]
    assert fulfilled.json()["user_deleted"] is True


async def test_admin_delete_student_keeps_pending_order(client: AsyncClient) -> None:
    nickname = "pytest-mall-deleted-by-admin"
    student, gift, order = await _redeem_pending(client, nickname, "pytest-keep-admin-del")
    admin = await admin_login(client)
    deleted = await client.delete(
        f"{API}/admin/users/{student['id']}",
        headers=auth_headers(admin["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text
    await _assert_order_kept_for_deleted_student(client, student, gift, order, nickname)


async def test_student_self_delete_keeps_pending_order(client: AsyncClient) -> None:
    nickname = "pytest-mall-self-deleted"
    student, gift, order = await _redeem_pending(client, nickname, "pytest-keep-self-del")
    deleted = await client.post(
        f"{API}/auth/delete-account",
        headers=auth_headers(student["access_token"]),
        json={"password": student["password"]},
    )
    assert deleted.status_code == 200, deleted.text
    await _assert_order_kept_for_deleted_student(client, student, gift, order, nickname)


async def test_legacy_mall_orders_table_is_rebuilt_with_nullable_user(tmp_path: Path) -> None:
    engine = create_async_engine(f"sqlite+aiosqlite:///{tmp_path / 'legacy.db'}")
    try:
        async with engine.begin() as conn:
            await conn.execute(
                text("CREATE TABLE users (id INTEGER PRIMARY KEY, username VARCHAR(64), nickname VARCHAR(64))")
            )
            await conn.execute(
                text(
                    """
                    CREATE TABLE mall_orders (
                      id INTEGER NOT NULL PRIMARY KEY,
                      user_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
                      gift_id INTEGER NOT NULL,
                      gift_title VARCHAR(128) NOT NULL,
                      cost INTEGER NOT NULL,
                      kind VARCHAR(7) NOT NULL,
                      status VARCHAR(8) NOT NULL,
                      verify_code VARCHAR(32) NOT NULL,
                      verified_at DATETIME,
                      verified_by_user_id INTEGER,
                      created_at DATETIME DEFAULT CURRENT_TIMESTAMP NOT NULL
                    )
                    """
                )
            )
            await conn.execute(text("CREATE INDEX ix_mall_orders_user_id ON mall_orders (user_id)"))
            await conn.execute(text("CREATE INDEX ix_mall_orders_gift_id ON mall_orders (gift_id)"))
            await conn.execute(text("INSERT INTO users VALUES (7, '19980007', ''), (8, '19980008', '小明')"))
            await conn.execute(
                text(
                    "INSERT INTO mall_orders (id, user_id, gift_id, gift_title, cost, kind, status, verify_code) "
                    "VALUES (1, 7, 3, '笔记本', 10, 'offline', 'pending', 'A'), "
                    "(2, 8, 3, '笔记本', 10, 'offline', 'verified', 'B')"
                )
            )

        async with engine.begin() as conn:
            await ensure_schema_patches(conn)
        async with engine.begin() as conn:
            await ensure_schema_patches(conn)

        async with engine.connect() as conn:
            cols = {
                r["name"]: r
                for r in (await conn.execute(text("PRAGMA table_info(mall_orders)"))).mappings()
            }
            assert cols["user_id"]["notnull"] == 0
            indexes = {
                r["name"] for r in (await conn.execute(text("PRAGMA index_list(mall_orders)"))).mappings()
            }
            assert {"ix_mall_orders_user_id", "ix_mall_orders_gift_id"} <= indexes
            tables = {
                r[0]
                for r in await conn.execute(text("SELECT name FROM sqlite_master WHERE type = 'table'"))
            }
            assert "mall_orders_old" not in tables
            rows = (
                await conn.execute(
                    text(
                        "SELECT id, user_id, status, user_username, user_nickname "
                        "FROM mall_orders ORDER BY id"
                    )
                )
            ).all()
            assert [tuple(r) for r in rows] == [
                (1, 7, "pending", "19980007", "19980007"),
                (2, 8, "verified", "19980008", "小明"),
            ]
            await conn.execute(text("UPDATE mall_orders SET user_id = NULL WHERE id = 1"))
    finally:
        await engine.dispose()


async def test_adjust_below_zero_is_rejected(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-adjust-floor")
    teacher = await login(client, "2001")
    resp = await client.post(
        f"{API}/teacher/points/adjust",
        headers=auth_headers(teacher["access_token"]),
        json={"user_id": student["id"], "delta": -1, "title": "pytest-overdraft"},
    )
    assert resp.status_code == 400, resp.text
    assert "积分不足" in resp.json()["detail"]
    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["points"] == 0


async def test_teacher_cannot_adjust_another_teacher(client: AsyncClient) -> None:
    teacher = await login(client, "2001")
    other = await create_user(client, role="teacher", nickname="pytest-not-student")
    resp = await client.post(
        f"{API}/teacher/points/adjust",
        headers=auth_headers(teacher["access_token"]),
        json={"user_id": other["id"], "delta": 5, "title": "pytest-bad-target"},
    )
    assert resp.status_code == 400, resp.text
    assert "只能调整学生积分" in resp.json()["detail"]
