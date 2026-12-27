from httpx import AsyncClient

from tests.helpers import API, auth_headers, login, pass_homework


async def test_homework_create_list_complete_flow(client: AsyncClient) -> None:
    student = await login(client, "1001")
    teacher = await login(client, "2001")

    create = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": "pytest-homework-cards",
            "subtitle": "自动化测试",
            "words": [{"en": "cat", "zh": "猫"}],
            "recipients": [
                {"student_id": student["user_id"], "modes": ["cards"]},
            ],
        },
    )
    assert create.status_code == 201, create.text
    hw = create.json()
    hw_id = hw["id"]
    assert hw["title"] == "pytest-homework-cards"
    assert len(hw["words"]) == 1
    assert hw["words"][0]["en"] == "cat"

    student_list = await client.get(
        f"{API}/homework",
        headers=auth_headers(student["access_token"]),
    )
    assert student_list.status_code == 200, student_list.text
    items = student_list.json()
    match = next((x for x in items if x["id"] == hw_id), None)
    assert match is not None
    assert match["done"] is False
    assert "cards" in match["allowed_modes"]

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert blocked.status_code == 400, blocked.text
    assert "未过关" in blocked.json()["detail"]

    await pass_homework(client, student["access_token"], hw)
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert complete.status_code == 200, complete.text
    assert complete.json()["done"] is True

    teacher_done = await client.get(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        params={"status": "done"},
    )
    assert teacher_done.status_code == 200, teacher_done.text
    summaries = teacher_done.json()["items"]
    done_row = next((x for x in summaries if x["id"] == hw_id), None)
    assert done_row is not None
    assert done_row["completed_count"] >= 1


async def test_homework_not_assigned_cannot_complete(client: AsyncClient) -> None:
    outsider = await login(client, "1001")
    teacher = await login(client, "2001")
    admin = await login(client, "admin", password="test-only-pass")

    created_user = await client.post(
        f"{API}/admin/users",
        headers=auth_headers(admin["access_token"]),
        json={
            "username": "19001110002",
            "password": "123456",
            "role": "student",
            "nickname": "pytest-other-student",
        },
    )
    assert created_user.status_code == 201, created_user.text
    other_id = created_user.json()["id"]

    create = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": "pytest-homework-not-for-1001",
            "subtitle": "未布置权限",
            "words": [{"en": "dog", "zh": "狗"}],
            "recipients": [
                {"student_id": other_id, "modes": ["cards"]},
            ],
        },
    )
    assert create.status_code == 201, create.text
    hw_id = create.json()["id"]

    outsider_list = await client.get(
        f"{API}/homework",
        headers=auth_headers(outsider["access_token"]),
    )
    assert outsider_list.status_code == 200, outsider_list.text
    assert all(x["id"] != hw_id for x in outsider_list.json())

    forbidden = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(outsider["access_token"]),
    )
    assert forbidden.status_code == 403, forbidden.text
    assert "未布置给你" in forbidden.json()["detail"]
