from httpx import AsyncClient

from tests.helpers import API, auth_headers, login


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
