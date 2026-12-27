"""限量资源并发不变量：库存、积分、交作业发分、唯一手机号。"""

from __future__ import annotations

import asyncio

from httpx import AsyncClient

from tests.helpers import (
    API,
    admin_login,
    auth_headers,
    create_user,
    fund_student,
    login,
    pass_homework,
)


async def test_concurrent_redeem_does_not_oversell_stock(client: AsyncClient) -> None:
    admin = await admin_login(client)
    gift_resp = await client.post(
        f"{API}/admin/mall/gifts",
        headers=auth_headers(admin["access_token"]),
        json={"title": "pytest-race-stock", "cost": 10, "stock": 1, "enabled": True},
    )
    assert gift_resp.status_code == 201, gift_resp.text
    gift_id = gift_resp.json()["id"]

    buyers = [await create_user(client, nickname=f"pytest-race-buyer-{i}") for i in range(4)]
    for buyer in buyers:
        await fund_student(
            client, user_id=buyer["id"], delta=10, title="pytest-race-stock-fund"
        )

    async def redeem(token: str):
        return await client.post(
            f"{API}/mall/redeem",
            headers=auth_headers(token),
            json={"gift_id": gift_id},
        )

    responses = await asyncio.gather(*[redeem(b["access_token"]) for b in buyers])
    successes = [r for r in responses if r.status_code == 201]
    failures = [r for r in responses if r.status_code != 201]
    assert len(successes) == 1, [(r.status_code, r.text) for r in responses]
    assert len(successes) + len(failures) == 4
    for failed in failures:
        assert failed.status_code == 400, failed.text
        assert "库存不足" in failed.json()["detail"]

    gifts = await client.get(
        f"{API}/admin/mall/gifts",
        headers=auth_headers(admin["access_token"]),
    )
    stock = next(row["stock"] for row in gifts.json() if row["id"] == gift_id)
    assert stock >= 0
    assert stock == 1 - len(successes)

    order_ids = []
    for buyer, resp in zip(buyers, responses, strict=True):
        orders = await client.get(
            f"{API}/mall/orders", headers=auth_headers(buyer["access_token"])
        )
        items = orders.json()["items"]
        if resp.status_code == 201:
            assert any(row["gift_id"] == gift_id for row in items)
            order_ids.append(resp.json()["id"])
            me = await client.get(
                f"{API}/auth/me", headers=auth_headers(buyer["access_token"])
            )
            assert me.json()["points"] == 0
        else:
            assert items == []
            me = await client.get(
                f"{API}/auth/me", headers=auth_headers(buyer["access_token"])
            )
            assert me.json()["points"] == 10
    assert len(order_ids) == len(successes)


async def test_concurrent_redeem_same_user_cannot_go_negative(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-race-points")
    await fund_student(
        client, user_id=student["id"], delta=10, title="pytest-race-points-fund"
    )
    admin = await admin_login(client)
    gift_resp = await client.post(
        f"{API}/admin/mall/gifts",
        headers=auth_headers(admin["access_token"]),
        json={"title": "pytest-race-balance", "cost": 10, "stock": 5, "enabled": True},
    )
    gift_id = gift_resp.json()["id"]

    async def redeem():
        return await client.post(
            f"{API}/mall/redeem",
            headers=auth_headers(student["access_token"]),
            json={"gift_id": gift_id},
        )

    responses = await asyncio.gather(*[redeem() for _ in range(4)])
    successes = [r for r in responses if r.status_code == 201]
    failures = [r for r in responses if r.status_code != 201]
    assert len(successes) == 1, [(r.status_code, r.text) for r in responses]
    for failed in failures:
        assert failed.status_code == 400, failed.text
        assert "积分不足" in failed.json()["detail"]
    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    points = int(me.json()["points"])
    assert points >= 0
    assert points == 10 - 10 * len(successes)

    orders = await client.get(
        f"{API}/mall/orders", headers=auth_headers(student["access_token"])
    )
    assert len(orders.json()["items"]) == len(successes)


async def test_concurrent_homework_complete_awards_points_once(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-race-submit")
    teacher = await login(client, "2001")
    created = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": "pytest-race-submit-hw",
            "words": [{"en": "cat", "zh": "猫"}],
            "recipients": [{"student_id": student["id"], "modes": ["cards"]}],
        },
    )
    assert created.status_code == 201, created.text
    hw_id = created.json()["id"]
    await pass_homework(client, student["access_token"], created.json())

    async def complete():
        return await client.post(
            f"{API}/homework/{hw_id}/complete",
            headers=auth_headers(student["access_token"]),
        )

    responses = await asyncio.gather(*[complete() for _ in range(4)])
    assert all(r.status_code == 200 for r in responses), [r.text for r in responses]
    awarded = sum(int(r.json().get("submit_points_delta") or 0) for r in responses)
    assert awarded == 5, [r.json() for r in responses]

    me = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert me.json()["points"] == 5
    ledger = await client.get(
        f"{API}/points/ledger",
        headers=auth_headers(student["access_token"]),
        params={"limit": 50},
    )
    awards = [
        row
        for row in ledger.json()["items"]
        if row["title"] == "交作业 · pytest-race-submit-hw" and row["delta"] == 5
    ]
    assert len(awards) == 1


async def test_concurrent_duplicate_username_creates_only_one(
    client: AsyncClient,
) -> None:
    admin = await admin_login(client)
    username = "19981111race"

    async def create():
        return await client.post(
            f"{API}/admin/users",
            headers=auth_headers(admin["access_token"]),
            json={
                "username": username,
                "password": "123456",
                "role": "student",
                "nickname": "pytest-race-user",
            },
        )

    gathered = await asyncio.gather(*[create() for _ in range(4)], return_exceptions=True)
    crashes = [item for item in gathered if isinstance(item, BaseException)]
    responses = [item for item in gathered if not isinstance(item, BaseException)]
    created = [r for r in responses if r.status_code == 201]
    rejected = [r for r in responses if r.status_code != 201]
    assert not crashes, crashes
    assert len(created) == 1, [(r.status_code, r.text) for r in responses]
    for resp in rejected:
        assert resp.status_code == 400, resp.text
        assert "手机号已存在" in resp.json()["detail"]

    listed = await client.get(
        f"{API}/admin/users",
        headers=auth_headers(admin["access_token"]),
        params={"keyword": username},
    )
    matches = [row for row in listed.json() if row["username"] == username]
    assert len(matches) == 1
