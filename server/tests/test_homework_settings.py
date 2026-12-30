"""后台配置作业跟读过关分。"""

from __future__ import annotations

import pytest
import pytest_asyncio
from httpx import AsyncClient

from tests.helpers import API, admin_login, auth_headers, create_user, eval_homework_speak, login
from tests.test_oral_eval_request import _LOUD, _Engine, _reply, engine  # noqa: F401

URL = f"{API}/admin/homework/settings"


@pytest_asyncio.fixture
async def admin(client: AsyncClient):
    headers = auth_headers((await admin_login(client))["access_token"])
    yield headers
    reset = await client.put(URL, headers=headers, json={"speak_pass_score": 60})
    assert reset.status_code == 200, reset.text


async def _set(client: AsyncClient, admin: dict, value: int) -> None:
    resp = await client.put(URL, headers=admin, json={"speak_pass_score": value})
    assert resp.status_code == 200, resp.text
    assert resp.json() == {"speak_pass_score": value}


async def _homework(client: AsyncClient, student_id: int) -> tuple[int, dict]:
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    created = await client.post(
        f"{API}/teacher/homework",
        headers=teacher,
        json={
            "title": "pytest-pass-score",
            "words": [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}],
            "recipients": [{"student_id": student_id, "modes": ["speak"]}],
        },
    )
    assert created.status_code == 201, created.text
    return created.json()["id"], teacher


async def _student_view(client: AsyncClient, token: str, hw_id: int) -> dict:
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    return next(row for row in listed.json() if row["id"] == hw_id)


async def test_configured_pass_score_drives_mastery(client: AsyncClient, admin: dict) -> None:
    student = await create_user(client, nickname="pytest-pass-score")
    admin.update(auth_headers((await admin_login(client))["access_token"]))
    token = student["access_token"]
    assert (await client.get(URL, headers=admin)).json() == {"speak_pass_score": 60}

    hw_id, teacher = await _homework(client, student["id"])
    view = await eval_homework_speak(client, token, hw_id, "cat", score=70)
    assert view["speak_pass_score"] == 60
    assert view["mastered_count"] == 1

    await _set(client, admin, 75)
    assert (await client.get(URL, headers=admin)).json() == {"speak_pass_score": 75}
    view = await _student_view(client, token, hw_id)
    assert view["speak_pass_score"] == 75
    assert view["mastered_count"] == 0
    assert view["word_mastery"][0]["mastered"] is False
    detail = (await client.get(f"{API}/teacher/homework/{hw_id}", headers=teacher)).json()
    assert detail["speak_pass_score"] == 75
    assert detail["recipients"][0]["mastered_count"] == 0
    assert detail["recipients"][0]["speak_unpassed_count"] == 2

    resp = await client.post(
        f"{API}/speech/evaluate",
        headers=auth_headers(token),
        data={"ref_text": "dog", "word": "dog", "homework_id": str(hw_id)},
        files={"audio": ("audio.wav", b"SCORE:075" + b"\x00" * 64, "audio/wav")},
    )
    assert resp.status_code == 200, resp.text
    assert resp.json()["speak_pass_score"] == 75
    blocked = await client.post(f"{API}/homework/{hw_id}/complete", headers=auth_headers(token))
    assert blocked.status_code == 400, blocked.text

    await _set(client, admin, 70)
    done = await client.post(f"{API}/homework/{hw_id}/complete", headers=auth_headers(token))
    assert done.status_code == 200, done.text
    assert done.json()["done"] is True

    await _set(client, admin, 100)
    view = await _student_view(client, token, hw_id)
    assert view["done"] is True
    assert view["mastered_count"] == 0


async def test_waive_uses_configured_pass_score(client: AsyncClient, admin: dict) -> None:
    student = await create_user(client, nickname="pytest-pass-waive")
    admin.update(auth_headers((await admin_login(client))["access_token"]))
    token = student["access_token"]
    hw_id, teacher = await _homework(client, student["id"])
    await eval_homework_speak(client, token, hw_id, "cat", score=70)
    await eval_homework_speak(client, token, hw_id, "dog", score=90)
    await _set(client, admin, 80)
    waived = await client.post(
        f"{API}/teacher/homework/{hw_id}/students/{student['id']}/speak-waive", headers=teacher
    )
    assert waived.status_code == 200, waived.text
    rows = {r["word"]: r for r in (await _student_view(client, token, hw_id))["word_mastery"]}
    assert rows["cat"]["speak_waived"] is True
    assert rows["dog"]["speak_waived"] is False


async def test_audio_quality_gate_follows_pass_score(
    client: AsyncClient, admin: dict, engine: _Engine  # noqa: F811
) -> None:
    student = await create_user(client, nickname="pytest-pass-quality")
    admin.update(auth_headers((await admin_login(client))["access_token"]))
    engine.reply = _reply(65, 10006)

    async def evaluate():
        return await client.post(
            f"{API}/speech/evaluate",
            headers=auth_headers(student["access_token"]),
            data={"ref_text": "cat"},
            files={"audio": ("audio.wav", _LOUD, "audio/wav")},
        )

    assert (await evaluate()).status_code == 200
    await _set(client, admin, 70)
    noisy = await evaluate()
    assert noisy.status_code == 422, noisy.text
    assert noisy.headers["x-speech-issue"] == "audio-quality"


@pytest.mark.parametrize("value", [1, 100])
async def test_pass_score_bounds_are_accepted(client: AsyncClient, admin: dict, value: int) -> None:
    await _set(client, admin, value)
    assert (await client.get(URL, headers=admin)).json() == {"speak_pass_score": value}


@pytest.mark.parametrize(
    "body",
    [{}, {"speak_pass_score": None}, {"speak_pass_score": 0}, {"speak_pass_score": -5},
     {"speak_pass_score": 101}, {"speak_pass_score": 60.5}, {"speak_pass_score": "70"},
     {"speak_pass_score": True}, {"speak_pass_score": [70]}],
)
async def test_bad_pass_score_is_rejected(client: AsyncClient, admin: dict, body: dict) -> None:
    await _set(client, admin, 65)
    resp = await client.put(URL, headers=admin, json=body)
    assert resp.status_code == 422, resp.text
    assert (await client.get(URL, headers=admin)).json() == {"speak_pass_score": 65}


async def test_only_admin_can_read_or_change_pass_score(client: AsyncClient, admin: dict) -> None:
    student = auth_headers((await login(client, "1001"))["access_token"])
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    for headers, code in ((student, 403), (teacher, 403), ({}, 401)):
        assert (await client.get(URL, headers=headers)).status_code == code
        resp = await client.put(URL, headers=headers, json={"speak_pass_score": 1})
        assert resp.status_code == code, resp.text
    assert (await client.get(URL, headers=admin)).json() == {"speak_pass_score": 60}
