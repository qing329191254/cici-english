"""学生查看老师给自己的跟读点评。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, create_user, eval_homework_speak, login


async def _assign(client: AsyncClient, teacher: dict, title: str, students: list[dict]) -> int:
    resp = await client.post(
        f"{API}/teacher/homework",
        headers=teacher,
        json={
            "title": title,
            "words": [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}, {"en": "bird", "zh": "鸟"}],
            "recipients": [{"student_id": s["id"], "modes": ["speak"]} for s in students],
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()["id"]


async def _speak(client: AsyncClient, teacher: dict, student: dict, hw_id: int, word: str, score: int) -> int:
    await eval_homework_speak(client, student["access_token"], hw_id, word, score=score)
    rows = (await client.get(f"{API}/teacher/reviews", headers=teacher, params={"homework_id": hw_id})).json()
    return next(r["id"] for r in rows if r["student_id"] == student["id"] and r["word"] == word)


async def _review(client: AsyncClient, teacher: dict, review_id: int, comment: str) -> None:
    resp = await client.post(f"{API}/teacher/reviews/{review_id}", headers=teacher, json={"comment": comment})
    assert resp.status_code == 200, resp.text


async def _mine(client: AsyncClient, student: dict, hw_id: int, **params) -> list[dict]:
    resp = await client.get(
        f"{API}/homework/{hw_id}/speak-reviews", headers=auth_headers(student["access_token"]), params=params
    )
    assert resp.status_code == 200, resp.text
    return resp.json()


async def test_student_sees_only_own_comments(client: AsyncClient) -> None:
    a = await create_user(client, nickname="pytest-srev-a")
    b = await create_user(client, nickname="pytest-srev-b")
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    hw_id = await _assign(client, teacher, "pytest-srev", [a, b])
    other_hw = await _assign(client, teacher, "pytest-srev-other", [a])
    assert await _mine(client, a, hw_id) == []

    cat = await _speak(client, teacher, a, hw_id, "cat", 72)
    assert await _mine(client, a, hw_id) == []
    await _review(client, teacher, cat, "  元音再长一点  ")
    await _review(client, teacher, await _speak(client, teacher, a, hw_id, "dog", 80), "   ")
    await _speak(client, teacher, a, hw_id, "bird", 90)
    await _review(client, teacher, await _speak(client, teacher, b, hw_id, "cat", 60), "给 b 的")
    await _review(client, teacher, await _speak(client, teacher, a, other_hw, "cat", 65), "另一份作业")

    [row] = await _mine(client, a, hw_id, student_id=b["id"])
    assert (row["id"], row["word"], row["word_zh"], row["ai_score"], row["comment"]) == (
        cat, "cat", "猫", 72, "元音再长一点",
    )
    assert row["reviewed_at"]
    assert [r["comment"] for r in await _mine(client, b, hw_id)] == ["给 b 的"]

    await _speak(client, teacher, a, hw_id, "cat", 85)
    assert await _mine(client, a, hw_id) == []


async def test_speak_reviews_access_control(client: AsyncClient) -> None:
    a = await create_user(client, nickname="pytest-srev-guard")
    outsider = await create_user(client, nickname="pytest-srev-out")
    admin = auth_headers((await admin_login(client))["access_token"])
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    hw_id = await _assign(client, teacher, "pytest-srev-guard", [a])
    await _review(client, teacher, await _speak(client, teacher, a, hw_id, "cat", 70), "不错")

    url = f"{API}/homework/{hw_id}/speak-reviews"
    assert (await client.get(url)).status_code == 401
    assert (await client.get(url, headers=auth_headers("bad-token"))).status_code == 401
    for headers in (teacher, admin, auth_headers(outsider["access_token"])):
        resp = await client.get(url, headers=headers)
        assert resp.status_code == 403, resp.text
        assert "不错" not in resp.text
    mine = auth_headers(a["access_token"])
    assert (await client.get(f"{API}/homework/999999/speak-reviews", headers=mine)).status_code == 404
    assert (await client.get(f"{API}/homework/abc/speak-reviews", headers=mine)).status_code == 422
    assert [r["comment"] for r in await _mine(client, a, hw_id)] == ["不错"]
