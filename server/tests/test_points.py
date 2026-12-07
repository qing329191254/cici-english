from httpx import AsyncClient

from tests.helpers import API, auth_headers, login


async def test_teacher_adjust_points_updates_ledger(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")
    before_points = int(student["points"])

    adjust = await client.post(
        f"{API}/teacher/points/adjust",
        headers=auth_headers(teacher["access_token"]),
        json={
            "user_id": student["user_id"],
            "delta": 7,
            "title": "pytest-bonus",
        },
    )
    assert adjust.status_code == 200, adjust.text
    body = adjust.json()
    assert body["ok"] is True
    assert body["points"] == before_points + 7

    me = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(student["access_token"]),
    )
    assert me.status_code == 200
    assert me.json()["points"] == before_points + 7

    ledger = await client.get(
        f"{API}/points/ledger",
        headers=auth_headers(student["access_token"]),
    )
    assert ledger.status_code == 200, ledger.text
    items = ledger.json()["items"]
    assert any(row["title"] == "pytest-bonus" and row["delta"] == 7 for row in items)
