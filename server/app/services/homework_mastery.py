"""作业过关：按老师开放的模式，用系统评分判定每个词是否达标。"""

from __future__ import annotations

from sqlalchemy import case, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import HomeworkProgress, HomeworkSettings, HomeworkWord, HomeworkWordMastery
from app.schemas.homework_modes import modes_or_all

DEFAULT_SPEAK_PASS_SCORE = 60
CHOICE_KINDS = frozenset({"meaningChoice", "zhToEn", "listenMeaning"})
SPELL_KINDS = frozenset({"spelling", "exampleSpelling"})
PROGRESS_KINDS = CHOICE_KINDS | SPELL_KINDS | frozenset({"cards", "speak"})


async def _settings_row(db: AsyncSession) -> HomeworkSettings | None:
    return (
        await db.execute(select(HomeworkSettings).order_by(HomeworkSettings.id).limit(1))
    ).scalar_one_or_none()


async def speak_pass_score(db: AsyncSession) -> int:
    row = await _settings_row(db)
    return DEFAULT_SPEAK_PASS_SCORE if row is None else int(row.speak_pass_score)


async def set_speak_pass_score(db: AsyncSession, value: int) -> None:
    row = await _settings_row(db)
    if row is None:
        db.add(HomeworkSettings(id=1, speak_pass_score=value))
    else:
        row.speak_pass_score = value
    await db.flush()


def gates_for_modes(modes: list[str]) -> tuple[bool, bool, bool, bool]:
    """返回 (cards, choice, spell, speak) 是否作为过关项。

    只开放认读、没有测验模式时，过完卡片即可。
    一旦开放了选择 / 拼写 / 跟读，就按这些测验卡关，卡片只作练习。
    """
    mode_set = set(modes)
    need_choice = bool(mode_set & CHOICE_KINDS)
    need_spell = bool(mode_set & SPELL_KINDS)
    need_speak = "speak" in mode_set
    need_cards = "cards" in mode_set and not (need_choice or need_spell or need_speak)
    return need_cards, need_choice, need_spell, need_speak


def word_is_mastered(
    row: HomeworkWordMastery | None,
    *,
    need_cards: bool,
    need_choice: bool,
    need_spell: bool,
    need_speak: bool,
    pass_score: int,
) -> bool:
    if row is None:
        return False
    if need_cards and not row.cards_done:
        return False
    if need_choice and not row.choice_passed:
        return False
    if need_spell and not row.spell_passed:
        return False
    if need_speak and not speak_is_passed(row, pass_score):
        return False
    return True


def speak_is_passed(row: HomeworkWordMastery | None, pass_score: int) -> bool:
    if row is None:
        return False
    if bool(row.speak_waived):
        return True
    return row.speak_score is not None and float(row.speak_score) >= pass_score


async def homework_words(db: AsyncSession, homework_id: int) -> list[HomeworkWord]:
    return list(
        (
            await db.execute(
                select(HomeworkWord)
                .where(HomeworkWord.homework_id == homework_id)
                .order_by(HomeworkWord.sort_order, HomeworkWord.id)
            )
        )
        .scalars()
        .all()
    )


async def mastery_map(
    db: AsyncSession, *, homework_id: int, student_id: int
) -> dict[str, HomeworkWordMastery]:
    rows = list(
        (
            await db.execute(
                select(HomeworkWordMastery).where(
                    HomeworkWordMastery.homework_id == homework_id,
                    HomeworkWordMastery.student_id == student_id,
                )
            )
        )
        .scalars()
        .all()
    )
    return {row.word: row for row in rows}


async def mastery_summary(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    allowed_modes: list | None,
) -> tuple[bool, int, int]:
    words = await homework_words(db, homework_id)
    modes = modes_or_all(allowed_modes)
    need_cards, need_choice, need_spell, need_speak = gates_for_modes(modes)
    records = await mastery_map(db, homework_id=homework_id, student_id=student_id)
    pass_score = await speak_pass_score(db) if "speak" in modes else DEFAULT_SPEAK_PASS_SCORE
    mastered = 0
    for word in words:
        word_need_spell = _word_need_spell(word, modes, need_spell)
        if word_is_mastered(
            records.get(word.en),
            need_cards=need_cards,
            need_choice=need_choice,
            need_spell=word_need_spell,
            need_speak=need_speak,
            pass_score=pass_score,
        ):
            mastered += 1
    total = len(words)
    ready = total > 0 and mastered >= total
    return ready, mastered, total


def _word_need_spell(word: HomeworkWord, modes: list[str], need_spell: bool) -> bool:
    return need_spell and (
        "spelling" in modes or bool((word.example_en or "").strip())
    )


async def mastery_word_rows(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    allowed_modes: list | None,
) -> list[dict]:
    words = await homework_words(db, homework_id)
    modes = modes_or_all(allowed_modes)
    need_cards, need_choice, need_spell, need_speak = gates_for_modes(modes)
    records = await mastery_map(db, homework_id=homework_id, student_id=student_id)
    pass_score = await speak_pass_score(db) if "speak" in modes else DEFAULT_SPEAK_PASS_SCORE
    out: list[dict] = []
    for word in words:
        row = records.get(word.en)
        word_need_spell = _word_need_spell(word, modes, need_spell)
        out.append(
            {
                "word": word.en,
                "cards_done": bool(row.cards_done) if row is not None else False,
                "choice_passed": bool(row.choice_passed) if row is not None else False,
                "spell_passed": bool(row.spell_passed) if row is not None else False,
                "speak_score": None if row is None else row.speak_score,
                "speak_waived": bool(row.speak_waived) if row is not None else False,
                "mastered": word_is_mastered(
                    row,
                    need_cards=need_cards,
                    need_choice=need_choice,
                    need_spell=word_need_spell,
                    need_speak=need_speak,
                    pass_score=pass_score,
                ),
            }
        )
    return out


async def speak_unpassed_count(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    allowed_modes: list | None,
) -> int:
    modes = modes_or_all(allowed_modes)
    if "speak" not in modes:
        return 0
    words = await homework_words(db, homework_id)
    records = await mastery_map(db, homework_id=homework_id, student_id=student_id)
    pass_score = await speak_pass_score(db) if "speak" in modes else DEFAULT_SPEAK_PASS_SCORE
    return sum(1 for word in words if not speak_is_passed(records.get(word.en), pass_score))


async def waive_speak_for_student(
    db: AsyncSession, *, homework_id: int, student_id: int
) -> int:
    words = await homework_words(db, homework_id)
    pass_score = await speak_pass_score(db)
    waived = 0
    for word in words:
        row = await get_or_create_mastery(
            db, homework_id=homework_id, student_id=student_id, word=word.en
        )
        if speak_is_passed(row, pass_score):
            continue
        row.speak_waived = True
        waived += 1
    return waived


async def get_or_create_mastery(
    db: AsyncSession, *, homework_id: int, student_id: int, word: str
) -> HomeworkWordMastery:
    row = (
        await db.execute(
            select(HomeworkWordMastery).where(
                HomeworkWordMastery.homework_id == homework_id,
                HomeworkWordMastery.student_id == student_id,
                HomeworkWordMastery.word == word,
            )
        )
    ).scalar_one_or_none()
    if row is not None:
        return row
    row = HomeworkWordMastery(
        homework_id=homework_id,
        student_id=student_id,
        word=word,
    )
    db.add(row)
    await db.flush()
    return row


def counts_for_accuracy(word: HomeworkWord, kind: str, allowed_modes: list | None) -> bool:
    """只有该生在这个词上要过的选择、拼写关才计入正确率。"""
    modes = modes_or_all(allowed_modes)
    if kind not in modes:
        return False
    _, need_choice, need_spell, _ = gates_for_modes(modes)
    if kind in CHOICE_KINDS:
        return need_choice
    if kind in SPELL_KINDS:
        return _word_need_spell(word, modes, need_spell)
    return False


async def accuracy_by_homework(
    db: AsyncSession, homework_ids: list[int]
) -> dict[int, dict[int, float]]:
    """homework_id -> student_id -> 首次作答正确率（0–1）。"""
    if not homework_ids:
        return {}
    choice = HomeworkWordMastery.choice_first_correct
    spell = HomeworkWordMastery.spell_first_correct

    def _hits(col):
        return func.coalesce(func.sum(case((col.is_(True), 1), else_=0)), 0)

    rows = (
        await db.execute(
            select(
                HomeworkWordMastery.homework_id,
                HomeworkWordMastery.student_id,
                func.count(choice) + func.count(spell),
                _hits(choice) + _hits(spell),
            )
            .where(HomeworkWordMastery.homework_id.in_(homework_ids))
            .group_by(HomeworkWordMastery.homework_id, HomeworkWordMastery.student_id)
        )
    ).all()
    out: dict[int, dict[int, float]] = {}
    for hw_id, student_id, total, right in rows:
        if total:
            out.setdefault(int(hw_id), {})[int(student_id)] = int(right or 0) / int(total)
    return out


async def apply_word_progress(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    word: str,
    kind: str,
    correct: bool | None,
    score: float | None,
    track_accuracy: bool = False,
) -> HomeworkWordMastery:
    row = await get_or_create_mastery(
        db, homework_id=homework_id, student_id=student_id, word=word
    )
    first = track_accuracy and correct is not None
    if kind == "cards":
        row.cards_done = True
    elif kind in CHOICE_KINDS:
        if first and row.choice_first_correct is None and not row.choice_passed:
            row.choice_first_correct = bool(correct)
        if correct:
            row.choice_passed = True
    elif kind in SPELL_KINDS:
        if first and row.spell_first_correct is None and not row.spell_passed:
            row.spell_first_correct = bool(correct)
        if correct:
            row.spell_passed = True
    elif kind == "speak":
        if score is None:
            raise ValueError("跟读需要分数")
        safe = max(0.0, min(100.0, float(score)))
        prev = row.speak_score
        row.speak_score = safe if prev is None else max(float(prev), safe)
    else:
        raise ValueError("不支持的练习类型")
    return row


async def record_speak_score(
    db: AsyncSession,
    *,
    homework_id: int,
    student_id: int,
    word: str,
    score: float,
) -> None:
    await apply_word_progress(
        db,
        homework_id=homework_id,
        student_id=student_id,
        word=word,
        kind="speak",
        correct=None,
        score=score,
    )


async def student_progress_row(
    db: AsyncSession, *, homework_id: int, student_id: int
) -> HomeworkProgress | None:
    return (
        await db.execute(
            select(HomeworkProgress).where(
                HomeworkProgress.homework_id == homework_id,
                HomeworkProgress.student_id == student_id,
            )
        )
    ).scalar_one_or_none()
