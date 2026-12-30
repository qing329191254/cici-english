"""老师点评只能落在打开时看到的那次录音上。"""

from __future__ import annotations

import pytest
from httpx import AsyncClient
from sqlalchemy import update

from app.api.routes import homework as homework_routes
from app.db.models import HomeworkSpeakSubmission
from app.db.session import AsyncSessionLocal
from app.services import homework_speak
from tests.helpers import API, auth_headers, create_user
from tests.test_homework_speak_recording import _evaluate, _points, _reviews, _setup

STALE = "学生已重新录音，请刷新后再点评"


async def _pending(client: AsyncClient, name: str):
    student, teacher, hw_id = await _setup(client, name)
    await _evaluate(client, student, hw_id, 70)
    [row] = await _reviews(client, teacher, hw_id)
    return student, teacher, hw_id, row, f"{API}/teacher/reviews/{row['id']}"


async def _assert_untouched(client: AsyncClient, teacher: dict, url: str, version: str) -> None:
    saved = (await client.get(url, headers=teacher)).json()
    assert saved["status"] == "pending"
    assert not saved["comment"]
    assert saved["points_delta"] is None and saved["reviewed_at"] is None
    assert saved["recording_version"] == version


async def test_matching_version_submits_review(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, _, row, url = await _pending(client, "pytest-ver-ok")
    [key] = speak_storage
    version = row["recording_version"]
    assert version == homework_speak.recording_version(key)
    assert version not in key and "/" not in version
    assert (await client.get(url, headers=teacher)).json()["recording_version"] == version
    before, _ = await _points(client, student)

    body = {"comment": "好", "points_delta": 5, "recording_version": version}
    resp = await client.post(url, headers=teacher, json=body)
    assert resp.status_code == 200, resp.text
    assert (resp.json()["status"], resp.json()["recording_version"]) == ("done", version)
    again = await client.post(url, headers=teacher, json=body)
    assert again.status_code == 409 and again.json()["detail"] == "这条录音已经点评过了"
    assert await _points(client, student) == (before + 5, [5])


async def test_stale_version_is_rejected(client: AsyncClient, speak_storage: dict) -> None:
    student, teacher, hw_id, row, url = await _pending(client, "pytest-ver-stale")
    old = row["recording_version"]
    await _evaluate(client, student, hw_id, 90)
    [fresh] = await _reviews(client, teacher, hw_id)
    new = fresh["recording_version"]
    assert fresh["id"] == row["id"] and new != old
    before, _ = await _points(client, student)

    for version in (old, "", "bogus", next(iter(speak_storage))):
        resp = await client.post(
            url, headers=teacher, json={"comment": "旧点评", "points_delta": 5, "recording_version": version}
        )
        assert resp.status_code == 409, resp.text
        assert resp.json()["detail"] == STALE
        await _assert_untouched(client, teacher, url, new)
        assert await _points(client, student) == (before, [])

    bad = await client.post(url, headers=teacher, json={"recording_version": 123})
    assert bad.status_code == 422
    await _assert_untouched(client, teacher, url, new)

    ok = await client.post(url, headers=teacher, json={"comment": "新点评", "points_delta": 3, "recording_version": new})
    assert ok.status_code == 200, ok.text
    assert ok.json()["ai_score"] == 90
    assert await _points(client, student) == (before + 3, [3])


async def test_rerecord_during_submit_is_rejected(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch, speak_storage: dict
) -> None:
    student, teacher, _, row, url = await _pending(client, "pytest-ver-race")
    before, _ = await _points(client, student)
    load = homework_routes._load_review_bundle

    async def _load_then_rerecord(db, review_id, teacher_user):
        bundle = await load(db, review_id, teacher_user)
        async with AsyncSessionLocal() as other:
            await other.execute(
                update(HomeworkSpeakSubmission)
                .where(HomeworkSpeakSubmission.id == review_id)
                .values(audio_key="homework/rerecorded.wav")
            )
            await other.commit()
        return bundle

    monkeypatch.setattr(homework_routes, "_load_review_bundle", _load_then_rerecord)
    resp = await client.post(
        url, headers=teacher, json={"comment": "旧点评", "points_delta": 5, "recording_version": row["recording_version"]}
    )
    monkeypatch.setattr(homework_routes, "_load_review_bundle", load)
    assert resp.status_code == 409, resp.text
    assert resp.json()["detail"] == STALE
    await _assert_untouched(client, teacher, url, homework_speak.recording_version("homework/rerecorded.wav"))
    assert await _points(client, student) == (before, [])


async def test_version_is_optional_for_older_apps(client: AsyncClient, speak_storage: dict) -> None:
    _, teacher, hw_id, _, url = await _pending(client, "pytest-ver-legacy")
    resp = await client.post(url, headers=teacher, json={"comment": "旧版"})
    assert resp.status_code == 200, resp.text
    [row] = await _reviews(client, teacher, hw_id)
    assert row["status"] == "done"


async def test_versioned_review_access_control(client: AsyncClient, speak_storage: dict) -> None:
    other = auth_headers((await create_user(client, role="teacher", nickname="pytest-ver-other"))["access_token"])
    student, teacher, _, row, url = await _pending(client, "pytest-ver-guard")
    version = row["recording_version"]
    before, _ = await _points(client, student)
    body = {"comment": "越权", "points_delta": 5, "recording_version": version}

    assert (await client.get(url)).status_code == 401
    assert (await client.post(url, json=body)).status_code == 401
    assert (await client.post(url, headers=auth_headers("bad-token"), json=body)).status_code == 401
    for headers in (student, other):
        assert (await client.get(url, headers=headers)).status_code == 403
        resp = await client.post(url, headers=headers, json=body)
        assert resp.status_code == 403, resp.text
    assert (await client.post(f"{API}/teacher/reviews/999999", headers=teacher, json=body)).status_code == 404
    await _assert_untouched(client, teacher, url, version)
    assert await _points(client, student) == (before, [])
