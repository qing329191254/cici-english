"""作业布置、删除、词集、点评权限与跨端对账。"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone

from httpx import AsyncClient
from sqlalchemy import func, select

from app.db.cascade import purge_orphans
from app.db.models import (
    Homework,
    HomeworkProgress,
    HomeworkSpeakSubmission,
    HomeworkWord,
    HomeworkWordMastery,
)
from app.db.session import AsyncSessionLocal, engine
from tests.helpers import API, auth_headers, create_user, login, pass_homework


async def _assign(
    client: AsyncClient,
    *,
    teacher_token: str,
    student_id: int,
    title: str,
) -> dict:
    created = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher_token),
        json={
            "title": title,
            "subtitle": "delivery",
            "words": [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}],
            "recipients": [{"student_id": student_id, "modes": ["cards", "speak"]}],
        },
    )
    assert created.status_code == 201, created.text
    return created.json()


async def test_teacher_assign_student_sees_then_complete_updates_progress(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-hw-owner")
    teacher = await login(client, "2001")
    title = "pytest-hw-cross-side"
    hw = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=student["id"],
        title=title,
    )
    hw_id = hw["id"]

    listed = await client.get(
        f"{API}/homework", headers=auth_headers(student["access_token"])
    )
    assert listed.status_code == 200, listed.text
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["title"] == title
    assert match["done"] is False
    assert match["allowed_modes"] == ["cards", "speak"]

    detail_before = await client.get(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert detail_before.status_code == 200, detail_before.text
    recipient = next(
        row for row in detail_before.json()["recipients"] if row["student_id"] == student["id"]
    )
    assert recipient["done"] is False

    await pass_homework(client, student["access_token"], hw)
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert complete.status_code == 200, complete.text
    assert complete.json()["done"] is True

    listed_after = await client.get(
        f"{API}/homework", headers=auth_headers(student["access_token"])
    )
    again = next(row for row in listed_after.json() if row["id"] == hw_id)
    assert again["done"] is True

    detail_after = await client.get(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    done_row = next(
        row for row in detail_after.json()["recipients"] if row["student_id"] == student["id"]
    )
    assert done_row["done"] is True


async def test_delete_homework_removes_it_from_student_list(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-hw-delete")
    teacher = await login(client, "2001")
    hw = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=student["id"],
        title="pytest-hw-to-delete",
    )
    hw_id = hw["id"]
    deleted = await client.delete(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text

    listed = await client.get(
        f"{API}/homework", headers=auth_headers(student["access_token"])
    )
    assert all(row["id"] != hw_id for row in listed.json())

    missing = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert missing.status_code == 404, missing.text


async def test_deleted_homework_data_does_not_leak_into_next_homework(
    client: AsyncClient,
) -> None:
    first_student = await create_user(client, nickname="pytest-hw-reuse-a")
    other_student = await create_user(client, nickname="pytest-hw-reuse-b")
    teacher = await login(client, "2001")
    old = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=first_student["id"],
        title="pytest-hw-reuse-old",
    )
    await pass_homework(client, first_student["access_token"], old)
    done = await client.post(
        f"{API}/homework/{old['id']}/complete",
        headers=auth_headers(first_student["access_token"]),
    )
    assert done.status_code == 200, done.text
    deleted = await client.delete(
        f"{API}/teacher/homework/{old['id']}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text

    for_other = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=other_student["id"],
        title="pytest-hw-reuse-for-b",
    )
    first_list = await client.get(
        f"{API}/homework", headers=auth_headers(first_student["access_token"])
    )
    assert first_list.status_code == 200, first_list.text
    assert all(row["id"] != for_other["id"] for row in first_list.json())

    other_list = await client.get(
        f"{API}/homework", headers=auth_headers(other_student["access_token"])
    )
    other_row = next(row for row in other_list.json() if row["id"] == for_other["id"])
    assert other_row["done"] is False
    assert other_row["mastered_count"] == 0
    assert other_row["mastery_word_count"] == 2

    detail = await client.get(
        f"{API}/teacher/homework/{for_other['id']}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert [r["student_id"] for r in detail.json()["recipients"]] == [other_student["id"]]

    deleted_again = await client.delete(
        f"{API}/teacher/homework/{for_other['id']}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert deleted_again.status_code == 204, deleted_again.text
    again_for_first = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=first_student["id"],
        title="pytest-hw-reuse-for-a",
    )
    first_list = await client.get(
        f"{API}/homework", headers=auth_headers(first_student["access_token"])
    )
    row = next(r for r in first_list.json() if r["id"] == again_for_first["id"])
    assert row["done"] is False
    assert row["mastered_count"] == 0
    assert row["mastery_word_count"] == 2
    assert [w["en"] for w in row["words"]] == ["cat", "dog"]


async def test_startup_purges_rows_left_by_deleted_homework(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-hw-orphan")
    teacher = await login(client, "2001")
    kept = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=student["id"],
        title="pytest-hw-orphan-kept",
    )
    async with AsyncSessionLocal() as session:
        max_id = (await session.execute(select(func.max(Homework.id)))).scalar_one()
        orphan_id = int(max_id) + 1000
        session.add_all(
            [
                HomeworkWord(homework_id=orphan_id, en="ghost"),
                HomeworkProgress(homework_id=orphan_id, student_id=student["id"], done=True),
                HomeworkWordMastery(
                    homework_id=orphan_id,
                    student_id=student["id"],
                    word="ghost",
                    cards_done=True,
                ),
                HomeworkSpeakSubmission(
                    homework_id=orphan_id,
                    student_id=student["id"],
                    word="ghost",
                    audio_key="pytest/ghost.m4a",
                ),
            ]
        )
        await session.commit()

    async with engine.begin() as conn:
        await purge_orphans(conn)

    async with AsyncSessionLocal() as session:
        for model in (HomeworkWord, HomeworkProgress, HomeworkWordMastery, HomeworkSpeakSubmission):
            left = (
                await session.execute(
                    select(func.count()).select_from(model).where(model.homework_id == orphan_id)
                )
            ).scalar_one()
            assert left == 0, model.__tablename__
        kept_words = (
            await session.execute(
                select(func.count())
                .select_from(HomeworkWord)
                .where(HomeworkWord.homework_id == kept["id"])
            )
        ).scalar_one()
        assert kept_words == 2

    listed = await client.get(f"{API}/homework", headers=auth_headers(student["access_token"]))
    assert any(row["id"] == kept["id"] for row in listed.json())


async def test_other_teacher_cannot_read_or_delete_foreign_homework(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-hw-foreign")
    owner = await login(client, "2001")
    outsider = await create_user(client, role="teacher", nickname="pytest-hw-outsider")
    hw = await _assign(
        client,
        teacher_token=owner["access_token"],
        student_id=student["id"],
        title="pytest-hw-owned-by-2001",
    )
    hw_id = hw["id"]

    peek = await client.get(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(outsider["access_token"]),
    )
    assert peek.status_code == 403, peek.text

    delete = await client.delete(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(outsider["access_token"]),
    )
    assert delete.status_code == 403, delete.text

    still = await client.get(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(owner["access_token"]),
    )
    assert still.status_code == 200, still.text


async def test_word_set_entries_roundtrip_and_student_forbidden(
    client: AsyncClient,
) -> None:
    teacher = await login(client, "2001")
    student = await create_user(client, nickname="pytest-wordset-student")
    created = await client.post(
        f"{API}/teacher/word-sets",
        headers=auth_headers(teacher["access_token"]),
        json={"title": "pytest-delivery-set", "subtitle": "验收"},
    )
    assert created.status_code == 201, created.text
    set_id = created.json()["id"]

    replaced = await client.put(
        f"{API}/teacher/word-sets/{set_id}/entries",
        headers=auth_headers(teacher["access_token"]),
        json={"entries": [{"en": "planet", "zh": "行星"}]},
    )
    assert replaced.status_code == 200, replaced.text
    assert any(row["en"] == "planet" for row in replaced.json()["entries"])

    listed = await client.get(
        f"{API}/teacher/word-sets",
        headers=auth_headers(teacher["access_token"]),
    )
    found = next(row for row in listed.json() if row["id"] == set_id)
    assert any(row["en"] == "planet" and row["zh"] == "行星" for row in found["entries"])

    forbidden = await client.put(
        f"{API}/teacher/word-sets/{set_id}/entries",
        headers=auth_headers(student["access_token"]),
        json={"entries": [{"en": "hack", "zh": "黑客"}]},
    )
    assert forbidden.status_code == 403, forbidden.text

    deleted = await client.delete(
        f"{API}/teacher/word-sets/{set_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text
    listed_after = await client.get(
        f"{API}/teacher/word-sets",
        headers=auth_headers(teacher["access_token"]),
    )
    assert all(row["id"] != set_id for row in listed_after.json())


async def test_admin_cannot_create_homework(client: AsyncClient) -> None:
    admin = await login(client, "admin", password="test-only-pass")
    student = await login(client, "1001")
    resp = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(admin["access_token"]),
        json={
            "title": "admin-should-not-assign",
            "words": [{"en": "cat", "zh": "猫"}],
            "recipients": [{"student_id": student["user_id"], "modes": ["cards"]}],
        },
    )
    assert resp.status_code == 400, resp.text
    assert "老师账号" in resp.json()["detail"]


async def test_speak_submit_requires_assignment_and_rejects_empty_audio(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-speak")
    outsider = await create_user(client, nickname="pytest-speak-outsider")
    teacher = await login(client, "2001")
    hw = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=student["id"],
        title="pytest-speak-hw",
    )
    hw_id = hw["id"]

    from app.core import oss

    forbidden = await client.post(
        f"{API}/homework/{hw_id}/speak-submissions",
        headers=auth_headers(outsider["access_token"]),
        data={"word": "cat", "ai_score": "90"},
        files={"audio": ("cat.wav", b"RIFF....", "audio/wav")},
    )
    if oss.is_configured():
        assert forbidden.status_code == 403, forbidden.text
    else:
        # 未配置对象存储（如 CI）时接口先于权限校验返回 503，此环境验证不了 403。
        assert forbidden.status_code == 503, forbidden.text

    empty = await client.post(
        f"{API}/homework/{hw_id}/speak-submissions",
        headers=auth_headers(student["access_token"]),
        data={"word": "cat", "ai_score": "90"},
        files={"audio": ("cat.wav", b"", "audio/wav")},
    )
    assert empty.status_code in {400, 503}, empty.text
    if empty.status_code == 400:
        assert "录音内容为空" in empty.json()["detail"]
    else:
        assert "对象存储未配置" in empty.json()["detail"]

    recorded = await client.post(
        f"{API}/homework/{hw_id}/speak-submissions",
        headers=auth_headers(student["access_token"]),
        data={"word": "cat", "ai_score": "88", "word_zh": "猫"},
        files={"audio": ("cat.wav", b"RIFF" + b"\x00" * 64, "audio/wav")},
    )
    if not oss.is_configured():
        assert recorded.status_code == 503, recorded.text
        reviews = await client.get(
            f"{API}/teacher/reviews",
            headers=auth_headers(teacher["access_token"]),
            params={"homework_id": hw_id},
        )
        assert reviews.status_code == 200, reviews.text
        assert reviews.json() == []
        return

    assert recorded.status_code == 201, recorded.text
    review_id = recorded.json()["id"]
    listed = await client.get(
        f"{API}/teacher/reviews",
        headers=auth_headers(teacher["access_token"]),
        params={"homework_id": hw_id},
    )
    assert any(row["id"] == review_id and row["status"] == "pending" for row in listed.json())

    other_teacher = await create_user(client, role="teacher", nickname="pytest-review-outsider")
    stolen = await client.post(
        f"{API}/teacher/reviews/{review_id}",
        headers=auth_headers(other_teacher["access_token"]),
        json={"comment": "不该成功", "points_delta": 1},
    )
    assert stolen.status_code == 403, stolen.text

    before = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    points_before = int(before.json()["points"])
    reviewed = await client.post(
        f"{API}/teacher/reviews/{review_id}",
        headers=auth_headers(teacher["access_token"]),
        json={"comment": "发音清楚", "points_delta": 3},
    )
    assert reviewed.status_code == 200, reviewed.text
    assert reviewed.json()["status"] == "done"
    assert reviewed.json()["comment"] == "发音清楚"
    assert reviewed.json()["points_delta"] == 3

    after = await client.get(
        f"{API}/auth/me", headers=auth_headers(student["access_token"])
    )
    assert after.json()["points"] == points_before + 3
    ledger = await client.get(
        f"{API}/points/ledger", headers=auth_headers(student["access_token"])
    )
    assert any(
        row["title"] == "作业跟读点评 · cat" and row["delta"] == 3
        for row in ledger.json()["items"]
    )


async def test_teacher_group_create_and_student_cannot_list(client: AsyncClient) -> None:
    teacher = await login(client, "2001")
    student = await create_user(client, nickname="pytest-group-member")
    created = await client.post(
        f"{API}/teacher/groups",
        headers=auth_headers(teacher["access_token"]),
        json={"name": "pytest-group", "member_ids": [student["id"]]},
    )
    assert created.status_code == 201, created.text
    group_id = created.json()["id"]
    listed = await client.get(
        f"{API}/teacher/groups",
        headers=auth_headers(teacher["access_token"]),
    )
    assert any(row["id"] == group_id and row["name"] == "pytest-group" for row in listed.json())

    forbidden = await client.get(
        f"{API}/teacher/groups",
        headers=auth_headers(student["access_token"]),
    )
    assert forbidden.status_code == 403, forbidden.text

    deleted = await client.delete(
        f"{API}/teacher/groups/{group_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text


async def test_done_homework_older_than_30_days_moves_to_older_bucket(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-hw-archive")
    teacher = await login(client, "2001")
    hw = await _assign(
        client,
        teacher_token=teacher["access_token"],
        student_id=student["id"],
        title="pytest-hw-archive-30d",
    )
    hw_id = hw["id"]
    await pass_homework(client, student["access_token"], hw)
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(student["access_token"]),
    )
    assert complete.status_code == 200, complete.text

    recent = await client.get(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        params={"status": "done", "older": False, "q": "pytest-hw-archive-30d"},
    )
    assert recent.status_code == 200, recent.text
    assert any(row["id"] == hw_id for row in recent.json()["items"])

    async with AsyncSessionLocal() as db:
        row = (
            await db.execute(select(Homework).where(Homework.id == hw_id))
        ).scalar_one()
        row.created_at = datetime.now(timezone.utc) - timedelta(days=31)
        await db.commit()

    recent_after = await client.get(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        params={"status": "done", "older": False, "q": "pytest-hw-archive-30d"},
    )
    older = await client.get(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        params={"status": "done", "older": True, "q": "pytest-hw-archive-30d"},
    )
    assert all(row["id"] != hw_id for row in recent_after.json()["items"])
    assert any(row["id"] == hw_id for row in older.json()["items"])
    counts = older.json()["counts"]
    assert counts["done_older"] >= 1
