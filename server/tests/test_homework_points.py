from httpx import AsyncClient

from tests.helpers import API, auth_headers, login, pass_homework


async def test_submit_homework_awards_points_once(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")
    before = int(student["points"])

    create = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": "pytest-submit-points",
            "subtitle": "交作业发分",
            "words": [{"en": "bird", "zh": "鸟"}],
            "recipients": [
                {"student_id": student["user_id"], "modes": ["cards"]},
            ],
        },
    )
    assert create.status_code == 201, create.text
    hw_id = create.json()["id"]

    await pass_homework(client, student["access_token"], create.json())
    first = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert first.status_code == 200, first.text
    first_body = first.json()
    assert first_body["done"] is True
    assert first_body["submit_points_delta"] == 5
    assert first_body["points"] == before + 5

    me_after_first = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(student["access_token"]),
    )
    assert me_after_first.status_code == 200
    assert me_after_first.json()["points"] == before + 5

    withdraw = await client.post(
        f"{API}/homework/{hw_id}/uncomplete",
        headers=auth_headers(student["access_token"]),
    )
    assert withdraw.status_code == 200, withdraw.text
    assert withdraw.json()["done"] is False

    me_after_withdraw = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(student["access_token"]),
    )
    assert me_after_withdraw.status_code == 200
    assert me_after_withdraw.json()["points"] == before + 5

    second = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert second.status_code == 200, second.text
    second_body = second.json()
    assert second_body["done"] is True
    assert second_body["submit_points_delta"] == 0
    assert second_body["points"] == before + 5

    me_after_second = await client.get(
        f"{API}/auth/me",
        headers=auth_headers(student["access_token"]),
    )
    assert me_after_second.status_code == 200
    assert me_after_second.json()["points"] == before + 5

    ledger = await client.get(
        f"{API}/points/ledger",
        headers=auth_headers(student["access_token"]),
    )
    assert ledger.status_code == 200, ledger.text
    titles = [
        row
        for row in ledger.json()["items"]
        if row["title"] == "交作业 · pytest-submit-points" and row["delta"] == 5
    ]
    assert len(titles) == 1
