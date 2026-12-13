"""积分不足、库存、下架、核销对账。"""

from __future__ import annotations

from httpx import AsyncClient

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
