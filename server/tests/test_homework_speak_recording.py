"""作业跟读录音和老师看到的分数都由服务端评测时保存。"""

from __future__ import annotations

import asyncio

import pytest
from httpx import AsyncClient, Response

from app.services import homework_speak, oral_eval
from tests.helpers import API, auth_headers, create_user, login


async def _setup(client: AsyncClient, name: str, modes: list[str] | None = None):
    student = await create_user(client, nickname=name)
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    created = await client.post(
        f"{API}/teacher/homework",
        headers=teacher,
        json={
            "title": name,
            "words": [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}],
            "recipients": [{"student_id": student["id"], "modes": modes or ["speak"]}],
        },
    )
    assert created.status_code == 201, created.text
    return auth_headers(student["access_token"]), teacher, created.json()["id"]


def _audio(score: int) -> bytes:
    return f"SCORE:{score:03d}".encode() + b"\x00" * 64


async def _evaluate(client: AsyncClient, headers: dict, hw_id: int | None, score: int, word: str = "cat", **extra) -> Response:
    data = {"ref_text": word, "word": word, **extra}
    if hw_id is not None:
        data["homework_id"] = str(hw_id)
    return await client.post(
        f"{API}/speech/evaluate", headers=headers, data=data,
        files={"audio": ("audio.wav", _audio(score), "audio/wav")},
    )


async def _reviews(client: AsyncClient, teacher: dict, hw_id: int) -> list[dict]:
    resp = await client.get(f"{API}/teacher/reviews", headers=teacher, params={"homework_id": hw_id})
    assert resp.status_code == 200, resp.text
    return resp.json()


async def _recipient(client: AsyncClient, teacher: dict, hw_id: int) -> dict:
    return (await client.get(f"{API}/teacher/homework/{hw_id}", headers=teacher)).json()["recipients"][0]


async def test_evaluation_stores_recording_and_server_score(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-rec-ok")
    resp = await _evaluate(client, student, hw_id, 55, ai_score="100", word_zh="伪造")
    assert resp.status_code == 200, resp.text
    assert resp.json()["recording_sync_error"] is None
    assert list(speak_storage.values()) == [_audio(55)]

    [row] = await _reviews(client, teacher, hw_id)
    assert (row["word"], row["word_zh"], row["ai_score"], row["status"]) == ("cat", "猫", 55, "pending")
    view = await _recipient(client, teacher, hw_id)
    assert view["recording_count"] == 1
    assert round(view["speak_score"]) == 55

    legacy = await client.post(
        f"{API}/homework/{hw_id}/speak-submissions", headers=student,
        data={"word": "cat", "ai_score": "100", "word_zh": "伪造"},
        files={"audio": ("audio.wav", b"other", "audio/wav")},
    )
    assert legacy.status_code == 201, legacy.text
    assert legacy.json()["id"] == row["id"]
    assert legacy.json()["ai_score"] == 55
    [again] = await _reviews(client, teacher, hw_id)
    assert (again["ai_score"], again["word_zh"]) == (55, "猫")
    assert len(speak_storage) == 1


async def test_rerecord_keeps_latest_score_for_teacher(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-rec-again")
    await _evaluate(client, student, hw_id, 80)
    [row] = await _reviews(client, teacher, hw_id)
    done = await client.post(f"{API}/teacher/reviews/{row['id']}", headers=teacher, json={"comment": "好", "points_delta": 0})
    assert done.status_code == 200, done.text

    await _evaluate(client, student, hw_id, 65)
    [row] = await _reviews(client, teacher, hw_id)
    assert row["ai_score"] == 65 and row["status"] == "pending"
    assert not row["comment"]
    assert list(speak_storage.values())[-1] == _audio(65)
    assert (await _recipient(client, teacher, hw_id))["mastered_count"] == 1


async def test_storage_failure_keeps_mastery(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch, speak_storage: dict
) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-rec-fail")

    def _boom(*_args) -> None:
        raise RuntimeError("down")

    monkeypatch.setattr(homework_speak, "store_audio", _boom)
    resp = await _evaluate(client, student, hw_id, 90)
    assert resp.status_code == 200, resp.text
    assert resp.json()["recording_sync_error"] == "录音上传失败"
    view = await _recipient(client, teacher, hw_id)
    assert (view["mastered_count"], view["recording_count"]) == (1, 0)

    monkeypatch.setattr(homework_speak, "storage_ready", lambda: False)
    resp = await _evaluate(client, student, hw_id, 90, word="dog")
    assert resp.json()["recording_sync_error"] == "对象存储未配置，无法保存录音"
    assert await _reviews(client, teacher, hw_id) == []

    monkeypatch.setattr(homework_speak, "storage_ready", lambda: True)
    monkeypatch.setattr(homework_speak, "MAX_AUDIO_BYTES", 10)
    resp = await _evaluate(client, student, hw_id, 90, word="dog")
    assert resp.json()["recording_sync_error"] == "录音过大（上限 8MB）"
    assert speak_storage == {}


async def test_rejected_or_free_practice_stores_nothing(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch, speak_storage: dict
) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-rec-guard")
    outsider = auth_headers((await create_user(client, nickname="pytest-rec-out"))["access_token"])

    free = await _evaluate(client, student, None, 90)
    assert free.status_code == 200 and free.json()["recording_sync_error"] is None
    assert (await _evaluate(client, outsider, hw_id, 90)).status_code == 403
    assert (await _evaluate(client, teacher, hw_id, 90)).status_code == 403
    assert (await _evaluate(client, {}, hw_id, 90)).status_code == 401
    assert (await _evaluate(client, student, hw_id, 90, word="pig")).status_code == 400

    async def _fail(**_kwargs):
        raise oral_eval.OralEvalError("down")

    monkeypatch.setattr(oral_eval, "evaluate_audio", _fail)
    assert (await _evaluate(client, student, hw_id, 90)).status_code == 502
    assert speak_storage == {}
    assert await _reviews(client, teacher, hw_id) == []

    url = f"{API}/homework/{hw_id}/speak-submissions"
    assert (await client.post(url, data={"word": "cat"})).status_code == 401
    assert (await client.post(url, headers=teacher, data={"word": "cat"})).status_code == 403
    assert (await client.post(url, headers=outsider, data={"word": "cat"})).status_code == 403
    assert (await client.post(url, headers=student, data={"word": " "})).status_code == 400
    assert (await client.post(url, headers=student, data={"word": "cat", "ai_score": "100"})).status_code == 409
    missing = await client.post(f"{API}/homework/999999/speak-submissions", headers=student, data={"word": "cat"})
    assert missing.status_code == 404
    assert await _reviews(client, teacher, hw_id) == []


async def _points(client: AsyncClient, student: dict) -> tuple[int, list[int]]:
    me = (await client.get(f"{API}/auth/me", headers=student)).json()
    ledger = (await client.get(f"{API}/points/ledger", headers=student)).json()["items"]
    return me["points"], [r["delta"] for r in ledger if r["title"].startswith("作业跟读点评")]


async def test_review_settles_points_once_per_recording(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-review-once")
    await _evaluate(client, student, hw_id, 80)
    [row] = await _reviews(client, teacher, hw_id)
    url = f"{API}/teacher/reviews/{row['id']}"
    before, _ = await _points(client, student)

    first = await client.post(url, headers=teacher, json={"comment": "好", "points_delta": 5})
    assert first.status_code == 200, first.text
    for body in ({"comment": "好", "points_delta": 5}, {"comment": "改", "points_delta": -1}, {}):
        again = await client.post(url, headers=teacher, json=body)
        assert again.status_code == 409, again.text
        assert again.json()["detail"] == "这条录音已经点评过了"
    saved = (await client.get(url, headers=teacher)).json()
    assert (saved["status"], saved["comment"], saved["points_delta"]) == ("done", "好", 5)
    assert await _points(client, student) == (before + 5, [5])

    await _evaluate(client, student, hw_id, 90)
    second = await client.post(url, headers=teacher, json={"comment": "更好", "points_delta": 3})
    assert second.status_code == 200, second.text
    points, ledger = await _points(client, student)
    assert points == before + 8 and sorted(ledger) == [3, 5]


async def test_concurrent_reviews_award_once(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-review-race")
    await _evaluate(client, student, hw_id, 80)
    [row] = await _reviews(client, teacher, hw_id)
    before, _ = await _points(client, student)
    url = f"{API}/teacher/reviews/{row['id']}"
    results = await asyncio.gather(
        *(client.post(url, headers=teacher, json={"comment": "好", "points_delta": 5}) for _ in range(3))
    )
    assert sorted(r.status_code for r in results) == [200, 409, 409]
    assert await _points(client, student) == (before + 5, [5])


async def test_rejected_review_leaves_recording_pending(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id = await _setup(client, "pytest-review-reject")
    other = auth_headers((await create_user(client, role="teacher", nickname="pytest-review-other"))["access_token"])
    await _evaluate(client, student, hw_id, 80)
    [row] = await _reviews(client, teacher, hw_id)
    url = f"{API}/teacher/reviews/{row['id']}"
    before, _ = await _points(client, student)
    assert before < 100

    assert (await client.post(url, json={"points_delta": 5})).status_code == 401
    assert (await client.post(url, headers=student, json={"points_delta": 5})).status_code == 403
    assert (await client.post(url, headers=other, json={"points_delta": 5})).status_code == 403
    assert (await client.post(url, headers=teacher, json={"points_delta": 101})).status_code == 422
    short = await client.post(url, headers=teacher, json={"comment": "扣", "points_delta": -100})
    assert short.status_code == 400, short.text
    assert (await client.post(f"{API}/teacher/reviews/999999", headers=teacher, json={})).status_code == 404

    saved = (await client.get(url, headers=teacher)).json()
    assert saved["status"] == "pending" and not saved["comment"]
    assert await _points(client, student) == (before, [])

    ok = await client.post(url, headers=teacher, json={"comment": "好", "points_delta": 5})
    assert ok.status_code == 200, ok.text
    assert await _points(client, student) == (before + 5, [5])
