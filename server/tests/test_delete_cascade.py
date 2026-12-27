"""删除作业 / 词集 / 分组 / 用户时子表一并清理（SQLite 未开外键，CASCADE 不会自动执行）。"""

from __future__ import annotations

from httpx import AsyncClient
from sqlalchemy import func, select

from app.db.models import (
    Homework,
    HomeworkProgress,
    HomeworkWord,
    HomeworkWordMastery,
    PointsLedger,
    TeacherGroup,
    TeacherGroupMember,
    TeacherWordEntry,
    TeacherWordSet,
)
from app.db.session import AsyncSessionLocal
from tests.helpers import (
    API,
    admin_login,
    auth_headers,
    create_user,
    fund_student,
    pass_homework,
)


async def _count(model, *where) -> int:
    async with AsyncSessionLocal() as session:
        return (
            await session.execute(select(func.count()).select_from(model).where(*where))
        ).scalar_one()


async def _teacher_with_data(client: AsyncClient, student_id: int) -> dict:
    teacher = await create_user(client, role="teacher", nickname="pytest-cascade-teacher")
    headers = auth_headers(teacher["access_token"])
    hw = await client.post(
        f"{API}/teacher/homework",
        headers=headers,
        json={
            "title": "pytest-cascade-hw",
            "words": [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}],
            "recipients": [{"student_id": student_id, "modes": ["cards"]}],
        },
    )
    assert hw.status_code == 201, hw.text
    group = await client.post(
        f"{API}/teacher/groups",
        headers=headers,
        json={"name": "pytest-cascade-group", "member_ids": [student_id]},
    )
    assert group.status_code == 201, group.text
    word_set = await client.post(
        f"{API}/teacher/word-sets",
        headers=headers,
        json={"title": "pytest-cascade-set", "subtitle": ""},
    )
    assert word_set.status_code == 201, word_set.text
    entries = await client.put(
        f"{API}/teacher/word-sets/{word_set.json()['id']}/entries",
        headers=headers,
        json={"entries": [{"en": "planet", "zh": "行星"}]},
    )
    assert entries.status_code == 200, entries.text
    teacher.update(
        hw_id=hw.json()["id"],
        group_id=group.json()["id"],
        set_id=word_set.json()["id"],
    )
    return teacher


async def test_admin_delete_teacher_removes_their_homework_groups_and_word_sets(
    client: AsyncClient,
) -> None:
    student = await create_user(client, nickname="pytest-cascade-student")
    teacher = await _teacher_with_data(client, student["id"])
    await pass_homework(client, student["access_token"], teacher["hw_id"])

    admin = await admin_login(client)
    deleted = await client.delete(
        f"{API}/admin/users/{teacher['id']}",
        headers=auth_headers(admin["access_token"]),
    )
    assert deleted.status_code == 204, deleted.text

    hw_id, group_id, set_id = teacher["hw_id"], teacher["group_id"], teacher["set_id"]
    assert await _count(Homework, Homework.id == hw_id) == 0
    assert await _count(HomeworkWord, HomeworkWord.homework_id == hw_id) == 0
    assert await _count(HomeworkProgress, HomeworkProgress.homework_id == hw_id) == 0
    assert await _count(HomeworkWordMastery, HomeworkWordMastery.homework_id == hw_id) == 0
    assert await _count(TeacherGroup, TeacherGroup.id == group_id) == 0
    assert await _count(TeacherGroupMember, TeacherGroupMember.group_id == group_id) == 0
    assert await _count(TeacherWordSet, TeacherWordSet.id == set_id) == 0
    assert await _count(TeacherWordEntry, TeacherWordEntry.word_set_id == set_id) == 0

    listed = await client.get(f"{API}/homework", headers=auth_headers(student["access_token"]))
    assert listed.status_code == 200, listed.text
    assert all(row["id"] != hw_id for row in listed.json())


async def test_student_delete_account_removes_their_rows(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-cascade-self")
    teacher = await _teacher_with_data(client, student["id"])
    await pass_homework(client, student["access_token"], teacher["hw_id"])
    await fund_student(client, user_id=student["id"], delta=7, title="pytest-cascade-fund")
    sid = student["id"]
    assert await _count(PointsLedger, PointsLedger.user_id == sid) == 1

    deleted = await client.post(
        f"{API}/auth/delete-account",
        headers=auth_headers(student["access_token"]),
        json={"password": "123456"},
    )
    assert deleted.status_code == 200, deleted.text

    assert await _count(PointsLedger, PointsLedger.user_id == sid) == 0
    assert await _count(HomeworkProgress, HomeworkProgress.student_id == sid) == 0
    assert await _count(HomeworkWordMastery, HomeworkWordMastery.student_id == sid) == 0
    assert await _count(TeacherGroupMember, TeacherGroupMember.student_id == sid) == 0
    assert await _count(Homework, Homework.id == teacher["hw_id"]) == 1

    detail = await client.get(
        f"{API}/teacher/homework/{teacher['hw_id']}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert detail.status_code == 200, detail.text
    assert detail.json()["recipients"] == []


async def test_delete_group_and_word_set_remove_children(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-cascade-group-member")
    teacher = await _teacher_with_data(client, student["id"])
    headers = auth_headers(teacher["access_token"])

    group_deleted = await client.delete(
        f"{API}/teacher/groups/{teacher['group_id']}", headers=headers
    )
    assert group_deleted.status_code == 204, group_deleted.text
    assert (
        await _count(TeacherGroupMember, TeacherGroupMember.group_id == teacher["group_id"])
        == 0
    )

    set_deleted = await client.delete(
        f"{API}/teacher/word-sets/{teacher['set_id']}", headers=headers
    )
    assert set_deleted.status_code == 204, set_deleted.text
    assert (
        await _count(TeacherWordEntry, TeacherWordEntry.word_set_id == teacher["set_id"])
        == 0
    )
