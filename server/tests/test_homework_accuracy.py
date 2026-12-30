"""老师作业正确率：每个词的选择、拼写只算首次作答。"""

from __future__ import annotations

from httpx import AsyncClient, Response
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from app.db.migrate import ensure_schema_patches
from app.db.models import HomeworkWordMastery
from app.db.session import AsyncSessionLocal, Base
from tests.helpers import API, auth_headers, create_user, eval_homework_speak, login

WORDS = [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}]


async def _assign(client: AsyncClient, title: str, recipients: list[tuple[dict, list[str]]], words=None):
    teacher = auth_headers((await login(client, "2001"))["access_token"])
    resp = await client.post(
        f"{API}/teacher/homework",
        headers=teacher,
        json={
            "title": title,
            "words": words or WORDS,
            "recipients": [{"student_id": s["id"], "modes": modes} for s, modes in recipients],
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()["id"], teacher


async def _answer(client: AsyncClient, student: dict, hw_id: int, word: str, kind: str, correct=None) -> Response:
    return await client.post(
        f"{API}/homework/{hw_id}/word-progress",
        headers=auth_headers(student["access_token"]),
        json={"word": word, "kind": kind, "correct": correct},
    )


async def _ok(client: AsyncClient, student: dict, hw_id: int, word: str, kind: str, correct=None) -> None:
    resp = await _answer(client, student, hw_id, word, kind, correct)
    assert resp.status_code == 200, resp.text


async def _detail(client: AsyncClient, teacher: dict, hw_id: int) -> dict[int, float | None]:
    resp = await client.get(f"{API}/teacher/homework/{hw_id}", headers=teacher)
    assert resp.status_code == 200, resp.text
    return {r["student_id"]: r["accuracy"] for r in resp.json()["recipients"]}


async def _listed(client: AsyncClient, teacher: dict, title: str) -> float | None:
    resp = await client.get(f"{API}/teacher/homework", headers=teacher, params={"q": title})
    assert resp.status_code == 200, resp.text
    [item] = [row for row in resp.json()["items"] if row["title"] == title]
    return item["avg_accuracy"]


async def test_first_attempt_accuracy_in_list_and_detail(client: AsyncClient) -> None:
    a = await create_user(client, nickname="pytest-acc-a")
    b = await create_user(client, nickname="pytest-acc-b")
    c = await create_user(client, nickname="pytest-acc-c")
    modes = ["cards", "meaningChoice", "zhToEn", "spelling", "speak"]
    title = "pytest-acc-main"
    hw_id, teacher = await _assign(client, title, [(a, modes), (b, modes), (c, modes)])
    assert set((await _detail(client, teacher, hw_id)).values()) == {None}
    assert await _listed(client, teacher, title) is None

    await _ok(client, a, hw_id, "cat", "cards", False)
    await eval_homework_speak(client, a["access_token"], hw_id, "cat", score=90)
    await _ok(client, a, hw_id, "cat", "meaningChoice", None)
    assert (await _detail(client, teacher, hw_id))[a["id"]] is None

    await _ok(client, a, hw_id, "cat", "meaningChoice", False)
    await _ok(client, a, hw_id, "cat", "zhToEn", True)
    assert (await _detail(client, teacher, hw_id))[a["id"]] == 0.0
    await _ok(client, a, hw_id, "dog", "meaningChoice", True)
    await _ok(client, a, hw_id, "dog", "meaningChoice", False)
    assert (await _detail(client, teacher, hw_id))[a["id"]] == 0.5
    await _ok(client, a, hw_id, "cat", "spelling", True)
    await _ok(client, a, hw_id, "cat", "spelling", False)
    assert (await _detail(client, teacher, hw_id))[a["id"]] == 2 / 3
    await _ok(client, a, hw_id, "dog", "spelling", True)
    await _ok(client, b, hw_id, "cat", "meaningChoice", False)

    assert await _detail(client, teacher, hw_id) == {a["id"]: 0.75, b["id"]: 0.0, c["id"]: None}
    assert await _listed(client, teacher, title) == 0.375


async def test_only_enabled_gates_count(client: AsyncClient) -> None:
    s = await create_user(client, nickname="pytest-acc-gate")
    words = [
        {"en": "cat", "zh": "猫", "example_en": "The cat is cute.", "example_zh": "猫很可爱。"},
        {"en": "dog", "zh": "狗"},
    ]
    hw_id, teacher = await _assign(client, "pytest-acc-gate", [(s, ["exampleSpelling"])], words)
    await _ok(client, s, hw_id, "dog", "exampleSpelling", False)
    assert (await _detail(client, teacher, hw_id))[s["id"]] is None
    await _ok(client, s, hw_id, "cat", "exampleSpelling", True)
    assert (await _detail(client, teacher, hw_id))[s["id"]] == 1.0


async def test_legacy_passed_rows_are_not_first_attempts(client: AsyncClient) -> None:
    s = await create_user(client, nickname="pytest-acc-legacy")
    hw_id, teacher = await _assign(client, "pytest-acc-legacy", [(s, ["meaningChoice", "spelling"])])
    async with AsyncSessionLocal() as db:
        db.add(HomeworkWordMastery(
            homework_id=hw_id, student_id=s["id"], word="cat", choice_passed=True, spell_passed=True,
        ))
        await db.commit()
    await _ok(client, s, hw_id, "cat", "meaningChoice", False)
    await _ok(client, s, hw_id, "cat", "spelling", True)
    assert (await _detail(client, teacher, hw_id))[s["id"]] is None
    await _ok(client, s, hw_id, "dog", "spelling", False)
    assert (await _detail(client, teacher, hw_id))[s["id"]] == 0.0


async def test_rejected_reports_do_not_change_accuracy(client: AsyncClient) -> None:
    s = await create_user(client, nickname="pytest-acc-guard")
    outsider = await create_user(client, nickname="pytest-acc-out")
    other_teacher = await create_user(client, role="teacher", nickname="pytest-acc-t2")
    title = "pytest-acc-guard"
    hw_id, teacher = await _assign(client, title, [(s, ["meaningChoice"])])
    await _ok(client, s, hw_id, "cat", "meaningChoice", True)

    for word, kind, status in [
        ("dog", "spelling", 400),
        ("dog", "speak", 400),
        ("dog", "nonsense", 400),
        ("pig", "meaningChoice", 400),
        ("dog", "meaningChoice", 422),
    ]:
        correct = "maybe" if status == 422 else False
        resp = await _answer(client, s, hw_id, word, kind, correct)
        assert resp.status_code == status, resp.text
    assert (await _answer(client, outsider, hw_id, "dog", "meaningChoice", False)).status_code == 403
    assert (await _answer(client, s, 999999, "dog", "meaningChoice", False)).status_code == 404
    body = {"word": "dog", "kind": "meaningChoice", "correct": False}
    url = f"{API}/homework/{hw_id}/word-progress"
    assert (await client.post(url, json=body)).status_code == 401
    assert (await client.post(url, headers=teacher, json=body)).status_code == 403

    assert await _detail(client, teacher, hw_id) == {s["id"]: 1.0}
    assert await _listed(client, teacher, title) == 1.0

    detail = f"{API}/teacher/homework/{hw_id}"
    assert (await client.get(detail)).status_code == 401
    assert (await client.get(detail, headers=auth_headers(s["access_token"]))).status_code == 403
    other = auth_headers(other_teacher["access_token"])
    assert (await client.get(detail, headers=other)).status_code == 403
    listed = await client.get(f"{API}/teacher/homework", headers=other, params={"q": title})
    assert listed.json()["items"] == []
    mine = await client.get(f"{API}/homework", headers=auth_headers(s["access_token"]))
    assert all(not row.get("recipients") for row in mine.json())


async def test_migration_adds_first_attempt_columns() -> None:
    engine = create_async_engine("sqlite+aiosqlite://")
    try:
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
            await conn.execute(text("DROP TABLE homework_word_mastery"))
            await conn.execute(text(
                "CREATE TABLE homework_word_mastery (id INTEGER PRIMARY KEY, choice_passed BOOLEAN)"
            ))
            await conn.execute(text("INSERT INTO homework_word_mastery VALUES (1, 1)"))
        for _ in range(2):
            async with engine.begin() as conn:
                await ensure_schema_patches(conn)
        async with engine.connect() as conn:
            row = (await conn.execute(text(
                "SELECT choice_passed, choice_first_correct, spell_first_correct FROM homework_word_mastery"
            ))).one()
        assert tuple(row) == (1, None, None)
    finally:
        await engine.dispose()
