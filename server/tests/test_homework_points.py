from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, login, pass_homework


async def _create_and_pass(client: AsyncClient, student: dict, teacher: dict, title: str) -> int:
    create = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": title,
            "subtitle": "交作业发分",
            "words": [{"en": "bird", "zh": "鸟"}],
            "recipients": [
                {"student_id": student["user_id"], "modes": ["cards"]},
            ],
        },
    )
    assert create.status_code == 201, create.text
    await pass_homework(client, student["access_token"], create.json())
    return create.json()["id"]


async def test_admin_points_settings_controls_homework_award(client: AsyncClient) -> None:
    admin = await admin_login(client)
    headers = auth_headers(admin["access_token"])

    current = await client.get(f"{API}/admin/points/settings", headers=headers)
    assert current.status_code == 200, current.text
    assert current.json() == {"homework_submit_points": 5}

    for bad in (-1, 101):
        rejected = await client.put(
            f"{API}/admin/points/settings",
            headers=headers,
            json={"homework_submit_points": bad},
        )
        assert rejected.status_code == 422, rejected.text

    student = await login(client, "1001")
    teacher = await login(client, "2001")
    forbidden = await client.put(
        f"{API}/admin/points/settings",
        headers=auth_headers(teacher["access_token"]),
        json={"homework_submit_points": 50},
    )
    assert forbidden.status_code == 403, forbidden.text

    try:
        updated = await client.put(
            f"{API}/admin/points/settings",
            headers=headers,
            json={"homework_submit_points": 12},
        )
        assert updated.status_code == 200, updated.text
        assert updated.json() == {"homework_submit_points": 12}

        before = int(student["points"])
        hw_id = await _create_and_pass(client, student, teacher, "pytest-points-12")
        done = await client.post(
            f"{API}/homework/{hw_id}/complete",
            headers=auth_headers(student["access_token"]),
        )
        assert done.status_code == 200, done.text
        assert done.json()["submit_points_delta"] == 12
        assert done.json()["points"] == before + 12

        zero = await client.put(
            f"{API}/admin/points/settings",
            headers=headers,
            json={"homework_submit_points": 0},
        )
        assert zero.status_code == 200, zero.text

        hw_zero = await _create_and_pass(client, student, teacher, "pytest-points-0")
        done_zero = await client.post(
            f"{API}/homework/{hw_zero}/complete",
            headers=auth_headers(student["access_token"]),
        )
        assert done_zero.status_code == 200, done_zero.text
        assert done_zero.json()["done"] is True
        assert done_zero.json()["submit_points_delta"] == 0
        assert done_zero.json()["points"] == before + 12

        ledger = await client.get(
            f"{API}/points/ledger",
            headers=auth_headers(student["access_token"]),
        )
        titles = [row["title"] for row in ledger.json()["items"]]
        assert "交作业 · pytest-points-12" in titles
        assert "交作业 · pytest-points-0" not in titles
    finally:
        await client.put(
            f"{API}/admin/points/settings",
            headers=headers,
            json={"homework_submit_points": 5},
        )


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
