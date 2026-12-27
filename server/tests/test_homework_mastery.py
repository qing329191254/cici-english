import pytest
from httpx import AsyncClient

from tests.helpers import (
    API,
    auth_headers,
    create_user,
    eval_homework_speak,
    login,
    pass_homework,
)


async def _create(
    client: AsyncClient,
    *,
    student_id: int,
    modes: list[str],
    title: str,
    words: list[dict] | None = None,
) -> dict:
    teacher = await login(client, "2001")
    created = await client.post(
        f"{API}/teacher/homework",
        headers=auth_headers(teacher["access_token"]),
        json={
            "title": title,
            "words": words or [{"en": "cat", "zh": "猫"}, {"en": "dog", "zh": "狗"}],
            "recipients": [{"student_id": student_id, "modes": modes}],
        },
    )
    assert created.status_code == 201, created.text
    return created.json()


async def test_complete_blocked_until_required_modes_pass(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-gate")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["meaningChoice", "spelling", "speak"],
        title="pytest-mastery-all-gates",
    )
    hw_id = hw["id"]
    token = student["access_token"]

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert blocked.status_code == 400, blocked.text

    for word in ("cat", "dog"):
        wrong = await client.post(
            f"{API}/homework/{hw_id}/word-progress",
            headers=auth_headers(token),
            json={"word": word, "kind": "meaningChoice", "correct": False},
        )
        assert wrong.status_code == 200, wrong.text
        speak_denied = await client.post(
            f"{API}/homework/{hw_id}/word-progress",
            headers=auth_headers(token),
            json={"word": word, "kind": "speak", "score": 60},
        )
        assert speak_denied.status_code == 400, speak_denied.text
        await eval_homework_speak(client, token, hw_id, word, score=60)

    still_blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert still_blocked.status_code == 400, still_blocked.text
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastery_ready"] is False

    ready = await pass_homework(client, token, hw)
    assert ready["mastery_ready"] is True
    assert ready["mastered_count"] == 2

    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert complete.status_code == 200, complete.text
    assert complete.json()["done"] is True


async def test_choice_wrong_alone_blocks_complete(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-choice")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["meaningChoice"],
        title="pytest-mastery-choice-only",
    )
    token = student["access_token"]
    hw_id = hw["id"]

    for word in ("cat", "dog"):
        wrong = await client.post(
            f"{API}/homework/{hw_id}/word-progress",
            headers=auth_headers(token),
            json={"word": word, "kind": "meaningChoice", "correct": False},
        )
        assert wrong.status_code == 200, wrong.text
        assert wrong.json()["mastery_ready"] is False

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert blocked.status_code == 400, blocked.text

    for word in ("cat", "dog"):
        ok = await client.post(
            f"{API}/homework/{hw_id}/word-progress",
            headers=auth_headers(token),
            json={"word": word, "kind": "meaningChoice", "correct": True},
        )
        assert ok.status_code == 200, ok.text

    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastery_ready"] is True
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert complete.status_code == 200, complete.text


async def test_speak_pass_line_is_80(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-speak-line")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["speak"],
        title="pytest-mastery-speak-line",
    )
    token = student["access_token"]
    hw_id = hw["id"]

    denied = await client.post(
        f"{API}/homework/{hw_id}/word-progress",
        headers=auth_headers(token),
        json={"word": "cat", "kind": "speak", "score": 100},
    )
    assert denied.status_code == 400, denied.text
    assert "服务端评测" in denied.json()["detail"]

    low = await eval_homework_speak(client, token, hw_id, "cat", score=79)
    assert low["mastered_count"] == 0
    assert low["mastery_ready"] is False

    half = await eval_homework_speak(client, token, hw_id, "cat", score=80)
    assert half["mastered_count"] == 1
    assert half["mastery_ready"] is False

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert blocked.status_code == 400, blocked.text

    await eval_homework_speak(client, token, hw_id, "dog", score=80)
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert complete.status_code == 200, complete.text


async def test_speak_only_homework_ignores_choice(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-speak")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["speak"],
        title="pytest-mastery-speak-only",
    )
    token = student["access_token"]
    hw_id = hw["id"]

    denied = await client.post(
        f"{API}/homework/{hw_id}/word-progress",
        headers=auth_headers(token),
        json={"word": "cat", "kind": "spelling", "correct": True},
    )
    assert denied.status_code == 400, denied.text

    half = await eval_homework_speak(client, token, hw_id, "cat", score=88)
    assert half["mastered_count"] == 1
    assert half["mastery_ready"] is False

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert blocked.status_code == 400, blocked.text

    await pass_homework(client, token, hw)
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete",
        headers=auth_headers(token),
    )
    assert complete.status_code == 200, complete.text


async def test_speak_score_must_come_from_homework_word(
    client: AsyncClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    student = await create_user(client, nickname="pytest-mastery-speak-ref")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["speak"],
        title="pytest-mastery-speak-ref",
    )
    token = student["access_token"]
    hw_id = hw["id"]
    url = f"{API}/speech/evaluate"
    audio = ("audio.wav", b"SCORE:095" + b"\x00" * 64, "audio/wav")

    from app.api.routes import speech

    stub = speech.oral_eval.evaluate_audio
    seen: list[dict] = []

    async def _spy(**kwargs):
        seen.append(kwargs)
        return await stub(**kwargs)

    monkeypatch.setattr(speech.oral_eval, "evaluate_audio", _spy)

    swapped = await client.post(
        url,
        headers=auth_headers(token),
        data={"ref_text": "a", "homework_id": str(hw_id), "word": "cat"},
        files={"audio": audio},
    )
    assert swapped.status_code == 400, swapped.text
    assert swapped.json()["detail"] == "评测文本与作业单词不一致"
    assert seen == []

    foreign = await client.post(
        url,
        headers=auth_headers(token),
        data={"ref_text": "planet", "homework_id": str(hw_id), "word": "planet"},
        files={"audio": audio},
    )
    assert foreign.status_code == 400, foreign.text
    assert foreign.json()["detail"] == "单词不在这份作业里"
    assert seen == []

    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastered_count"] == 0

    ok = await client.post(
        url,
        headers=auth_headers(token),
        data={
            "ref_text": " Cat ",
            "homework_id": str(hw_id),
            "word": "cat",
            "core_type": "en.sent.score",
        },
        files={"audio": audio},
    )
    assert ok.status_code == 200, ok.text
    assert len(seen) == 1
    assert seen[0]["ref_text"] == "cat"
    assert seen[0]["core_type"] is None

    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastered_count"] == 1
    cat = next(row for row in match["word_mastery"] if row["word"] == "cat")
    assert cat["mastered"] is True


async def test_word_progress_rejects_outsiders_and_bad_input(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-guard")
    outsider = await create_user(client, nickname="pytest-mastery-outsider")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["meaningChoice"],
        title="pytest-mastery-guard",
    )
    hw_id = hw["id"]
    url = f"{API}/homework/{hw_id}/word-progress"
    body = {"word": "cat", "kind": "meaningChoice", "correct": True}
    teacher = await login(client, "2001")

    as_teacher = await client.post(
        url, headers=auth_headers(teacher["access_token"]), json=body
    )
    assert as_teacher.status_code == 403, as_teacher.text
    assert as_teacher.json()["detail"] == "仅学生可提交作业练习结果"

    as_outsider = await client.post(
        url, headers=auth_headers(outsider["access_token"]), json=body
    )
    assert as_outsider.status_code == 403, as_outsider.text
    assert as_outsider.json()["detail"] == "该作业未布置给你"

    anonymous = await client.post(url, json=body)
    assert anonymous.status_code == 401, anonymous.text

    missing = await client.post(
        f"{API}/homework/{hw_id + 100000}/word-progress",
        headers=auth_headers(student["access_token"]),
        json=body,
    )
    assert missing.status_code == 404, missing.text
    assert missing.json()["detail"] == "作业不存在"

    foreign_word = await client.post(
        url,
        headers=auth_headers(student["access_token"]),
        json={"word": "planet", "kind": "meaningChoice", "correct": True},
    )
    assert foreign_word.status_code == 400, foreign_word.text
    assert foreign_word.json()["detail"] == "单词不在这份作业里"

    bad_kind = await client.post(
        url,
        headers=auth_headers(student["access_token"]),
        json={"word": "cat", "kind": "bogus", "correct": True},
    )
    assert bad_kind.status_code == 400, bad_kind.text
    assert bad_kind.json()["detail"] == "不支持的练习类型"

    listed = await client.get(
        f"{API}/homework", headers=auth_headers(student["access_token"])
    )
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastered_count"] == 0
    assert match["mastery_ready"] is False


async def test_teacher_sees_mastery_and_can_waive_speak(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-teacher")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["speak"],
        title="pytest-mastery-teacher-view",
    )
    token = student["access_token"]
    hw_id = hw["id"]
    teacher = await login(client, "2001")

    detail = await client.get(
        f"{API}/teacher/homework/{hw_id}",
        headers=auth_headers(teacher["access_token"]),
    )
    assert detail.status_code == 200, detail.text
    recipient = next(
        row for row in detail.json()["recipients"] if row["student_id"] == student["id"]
    )
    assert recipient["mastered_count"] == 0
    assert recipient["mastery_word_count"] == 2
    assert recipient["speak_unpassed_count"] == 2

    await eval_homework_speak(client, token, hw_id, "cat", score=70)
    waived = await client.post(
        f"{API}/teacher/homework/{hw_id}/students/{student['id']}/speak-waive",
        headers=auth_headers(teacher["access_token"]),
    )
    assert waived.status_code == 200, waived.text
    recipient = next(
        row for row in waived.json()["recipients"] if row["student_id"] == student["id"]
    )
    assert recipient["mastered_count"] == 2
    assert recipient["speak_unpassed_count"] == 0

    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    match = next(row for row in listed.json() if row["id"] == hw_id)
    assert match["mastery_ready"] is True
    cat = next(row for row in match["word_mastery"] if row["word"] == "cat")
    assert cat["speak_waived"] is True
    assert cat["mastered"] is True


async def _student_view(client: AsyncClient, token: str, hw_id: int) -> dict:
    listed = await client.get(f"{API}/homework", headers=auth_headers(token))
    assert listed.status_code == 200, listed.text
    return next(row for row in listed.json() if row["id"] == hw_id)


async def test_speak_waive_rejects_outsiders_and_keeps_mastery(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-waive-guard")
    stranger = await create_user(client, nickname="pytest-waive-stranger")
    other_teacher = await create_user(client, role="teacher", nickname="pytest-waive-teacher")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["speak"],
        title="pytest-waive-guard",
    )
    choice_hw = await _create(
        client,
        student_id=student["id"],
        modes=["meaningChoice"],
        title="pytest-waive-no-speak",
    )
    hw_id = hw["id"]
    token = student["access_token"]
    url = f"{API}/teacher/homework/{hw_id}/students/{student['id']}/speak-waive"
    teacher = await login(client, "2001")

    async def recipient_counts() -> tuple[int, int]:
        detail = await client.get(
            f"{API}/teacher/homework/{hw_id}",
            headers=auth_headers(teacher["access_token"]),
        )
        assert detail.status_code == 200, detail.text
        row = next(
            r for r in detail.json()["recipients"] if r["student_id"] == student["id"]
        )
        return row["mastered_count"], row["speak_unpassed_count"]

    by_other_teacher = await client.post(
        url, headers=auth_headers(other_teacher["access_token"])
    )
    assert by_other_teacher.status_code == 403, by_other_teacher.text
    assert by_other_teacher.json()["detail"] == "无权操作此作业"

    by_student = await client.post(url, headers=auth_headers(token))
    assert by_student.status_code == 403, by_student.text

    anonymous = await client.post(url)
    assert anonymous.status_code == 401, anonymous.text

    not_recipient = await client.post(
        f"{API}/teacher/homework/{hw_id}/students/{stranger['id']}/speak-waive",
        headers=auth_headers(teacher["access_token"]),
    )
    assert not_recipient.status_code == 404, not_recipient.text
    assert not_recipient.json()["detail"] == "该学生不在这份作业里"

    no_speak = await client.post(
        f"{API}/teacher/homework/{choice_hw['id']}/students/{student['id']}/speak-waive",
        headers=auth_headers(teacher["access_token"]),
    )
    assert no_speak.status_code == 400, no_speak.text
    assert no_speak.json()["detail"] == "这份作业没有开放跟读"

    missing = await client.post(
        f"{API}/teacher/homework/{hw_id + 100000}/students/{student['id']}/speak-waive",
        headers=auth_headers(teacher["access_token"]),
    )
    assert missing.status_code == 404, missing.text

    assert await recipient_counts() == (0, 2)
    view = await _student_view(client, token, hw_id)
    assert view["mastery_ready"] is False
    assert view["mastered_count"] == 0
    assert all(row["speak_waived"] is False for row in view["word_mastery"])
    choice_view = await _student_view(client, token, choice_hw["id"])
    assert all(row["speak_waived"] is False for row in choice_view["word_mastery"])
    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert blocked.status_code == 400, blocked.text

    waived = await client.post(url, headers=auth_headers(teacher["access_token"]))
    assert waived.status_code == 200, waived.text
    assert await recipient_counts() == (2, 0)


async def test_spelling_wrong_does_not_pass(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-spell")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["spelling"],
        title="pytest-mastery-spell-only",
    )
    token = student["access_token"]
    hw_id = hw["id"]
    url = f"{API}/homework/{hw_id}/word-progress"

    for word in ("cat", "dog"):
        wrong = await client.post(
            url,
            headers=auth_headers(token),
            json={"word": word, "kind": "spelling", "correct": False},
        )
        assert wrong.status_code == 200, wrong.text
        assert wrong.json()["mastered_count"] == 0
        assert wrong.json()["mastery_ready"] is False

    view = await _student_view(client, token, hw_id)
    assert all(row["spell_passed"] is False for row in view["word_mastery"])
    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert blocked.status_code == 400, blocked.text
    assert "0/2" in blocked.json()["detail"]

    first = await client.post(
        url,
        headers=auth_headers(token),
        json={"word": "cat", "kind": "spelling", "correct": True},
    )
    assert first.status_code == 200, first.text
    assert first.json()["mastered_count"] == 1
    assert first.json()["mastery_ready"] is False
    still_blocked = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert still_blocked.status_code == 400, still_blocked.text

    second = await client.post(
        url,
        headers=auth_headers(token),
        json={"word": "dog", "kind": "spelling", "correct": True},
    )
    assert second.json()["mastery_ready"] is True
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert complete.status_code == 200, complete.text
    assert complete.json()["done"] is True


async def test_example_spelling_wrong_does_not_pass(client: AsyncClient) -> None:
    student = await create_user(client, nickname="pytest-mastery-example-spell")
    hw = await _create(
        client,
        student_id=student["id"],
        modes=["exampleSpelling"],
        title="pytest-mastery-example-spell",
        words=[
            {"en": "cat", "zh": "猫", "example_en": "The cat is cute.", "example_zh": "猫很可爱。"},
            {"en": "dog", "zh": "狗", "example_en": "I walk my dog.", "example_zh": "我遛狗。"},
        ],
    )
    token = student["access_token"]
    hw_id = hw["id"]
    url = f"{API}/homework/{hw_id}/word-progress"

    for word in ("cat", "dog"):
        wrong = await client.post(
            url,
            headers=auth_headers(token),
            json={"word": word, "kind": "exampleSpelling", "correct": False},
        )
        assert wrong.status_code == 200, wrong.text
        assert wrong.json()["mastered_count"] == 0

    blocked = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert blocked.status_code == 400, blocked.text

    for word in ("cat", "dog"):
        ok = await client.post(
            url,
            headers=auth_headers(token),
            json={"word": word, "kind": "exampleSpelling", "correct": True},
        )
        assert ok.status_code == 200, ok.text
    view = await _student_view(client, token, hw_id)
    assert view["mastered_count"] == 2
    assert view["mastery_ready"] is True
    complete = await client.post(
        f"{API}/homework/{hw_id}/complete", headers=auth_headers(token)
    )
    assert complete.status_code == 200, complete.text
