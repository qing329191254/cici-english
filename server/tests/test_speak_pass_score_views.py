"""薄弱词本、评分面板和老师点评读取的跟读过关分。"""

from __future__ import annotations

from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, create_user, login
from tests.test_homework_speak_recording import _evaluate, _reviews, _setup

PASS_URL = f"{API}/speech/pass-score"
SETTINGS = f"{API}/admin/homework/settings"


async def test_pass_score_is_readable_by_signed_in_users(client: AsyncClient) -> None:
    student = auth_headers((await create_user(client, nickname="pytest-pass-view"))["access_token"])
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    admin = auth_headers((await admin_login(client))["access_token"])
    try:
        assert (await client.get(PASS_URL, headers=student)).json() == {"speak_pass_score": 60}
        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 72})).status_code == 200
        for headers in (student, teacher, admin):
            resp = await client.get(PASS_URL, headers=headers)
            assert resp.status_code == 200, resp.text
            assert resp.json() == {"speak_pass_score": 72}

        assert (await client.get(PASS_URL)).status_code == 401
        assert (await client.put(PASS_URL, headers=student, json={"speak_pass_score": 1})).status_code == 405
        assert (await client.put(SETTINGS, headers=student, json={"speak_pass_score": 1})).status_code == 403
        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 101})).status_code == 422
        assert (await client.get(PASS_URL, headers=student)).json() == {"speak_pass_score": 72}
    finally:
        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 60})).status_code == 200


async def test_teacher_reviews_follow_pass_score(client: AsyncClient) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-review-pass")
    other = auth_headers((await create_user(client, role="teacher", nickname="pytest-review-pass-o"))["access_token"])
    admin = auth_headers((await admin_login(client))["access_token"])
    await _evaluate(client, student, hw_id, 60, word="cat")
    await _evaluate(client, student, hw_id, 59, word="dog")

    async def view() -> dict[str, tuple[int, bool]]:
        rows = await _reviews(client, teacher, hw_id)
        return {r["word"]: (r["speak_pass_score"], r["speak_passed"]) for r in rows}

    try:
        assert await view() == {"cat": (60, True), "dog": (60, False)}
        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 61})).status_code == 200
        assert await view() == {"cat": (61, False), "dog": (61, False)}

        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 50})).status_code == 200
        row = (await _reviews(client, teacher, hw_id))[0]
        url = f"{API}/teacher/reviews/{row['id']}"
        detail = (await client.get(url, headers=teacher)).json()
        assert (detail["speak_pass_score"], detail["speak_passed"]) == (50, True)
        done = (await client.post(url, headers=teacher, json={"comment": "好"})).json()
        assert (done["speak_pass_score"], done["speak_passed"]) == (50, True)

        assert (await client.get(url)).status_code == 401
        assert (await client.get(url, headers=student)).status_code == 403
        assert (await client.get(url, headers=other)).status_code == 403
        assert await _reviews(client, other, hw_id) == []
    finally:
        assert (await client.put(SETTINGS, headers=admin, json={"speak_pass_score": 60})).status_code == 200
