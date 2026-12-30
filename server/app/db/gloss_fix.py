"""一次性修正鲁科 6–9 年级已导入词条的中英对照。

数据按客户原文重新解析并逐条核对。只改仍是旧内容的词条，
运营后来手动改过的不动；作业、老师词集和收藏里的副本一并修正。
"""

from __future__ import annotations

import json
import logging
from collections import defaultdict
from pathlib import Path
from typing import Any

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    HomeworkSpeakSubmission,
    HomeworkWord,
    HomeworkWordMastery,
    SeedRecord,
    TeacherWordEntry,
    Textbook,
    TextbookUnit,
    UserWordFavorite,
    WordEntry,
    WordEntryKind,
)

logger = logging.getLogger(__name__)

FIX_NAME = "gloss_fix_luke_6_9"

FixData = dict[str, dict[str, dict[str, list[Any]]]]


def load_fix_data() -> FixData:
    path = Path(__file__).with_name("gloss_fix_data.json")
    return json.loads(path.read_text(encoding="utf-8"))


def _key(row: Any) -> tuple[str, str]:
    return row.en, row.zh or ""


def _ipa_untouched(current: str | None, item: dict[str, Any]) -> bool:
    """ipa_old 列出系统写入过的旧音标（含补音标前后两种），其余视为手动改过。"""
    return "ipa" in item and (current or "").strip() in item.get("ipa_old", ())


def _apply(row: Any, item: dict[str, Any]) -> None:
    row.en, row.zh = item["new"]
    if "kind" in item:
        row.kind = WordEntryKind(item["kind"])
    if not (row.ipa_us or "").strip() and _ipa_untouched(row.ipa_uk, item):
        row.ipa_uk = item["ipa"]
    example = item.get("example")
    if example and (row.example_en or "") == example[0]:
        row.example_en, row.example_zh = example[1], example[2]


async def _rename_progress(
    session: AsyncSession, homework_id: int, old: str, new: str, zh: str
) -> None:
    for model in (HomeworkWordMastery, HomeworkSpeakSubmission):
        rows = (
            await session.execute(
                select(model).where(model.homework_id == homework_id, model.word.in_([old, new]))
            )
        ).scalars().all()
        taken = {r.student_id for r in rows if r.word == new}
        for r in rows:
            if r.word != old:
                continue
            if old != new and r.student_id in taken:
                continue
            r.word = new
            if model is HomeworkSpeakSubmission:
                r.word_zh = zh


async def apply_gloss_fix(session: AsyncSession, data: FixData | None = None) -> int:
    """执行一次修正，返回改动的教材词条数。"""
    if await session.get(SeedRecord, FIX_NAME) is not None:
        return 0
    data = load_fix_data() if data is None else data
    units = (
        await session.execute(
            select(TextbookUnit, Textbook.title)
            .join(Textbook, Textbook.id == TextbookUnit.textbook_id)
            .where(Textbook.title.in_(list(data)))
        )
    ).all()

    updates: dict[tuple[str, str], dict[str, Any]] = {}
    deletes: set[tuple[str, str]] = set()
    changed = 0
    for unit, book in units:
        fix = data.get(book, {}).get(unit.title)
        if not fix:
            continue
        entries = list(
            (
                await session.execute(
                    select(WordEntry)
                    .where(WordEntry.unit_id == unit.id)
                    .order_by(WordEntry.sort_order, WordEntry.id)
                )
            ).scalars()
        )
        by_key = {_key(e): e for e in entries}
        present = {e.en for e in entries}
        unit_changed = 0

        for item in fix.get("update", []):
            old = tuple(item["old"])
            entry = by_key.get(old)
            if entry is None:
                continue
            new_en = item["new"][0]
            if new_en != entry.en and new_en in present:
                continue
            present.discard(entry.en)
            present.add(new_en)
            _apply(entry, item)
            updates.setdefault(old, item)
            unit_changed += 1

        for old_pair in fix.get("delete", []):
            old = tuple(old_pair)
            entry = by_key.get(old)
            if entry is None:
                continue
            entries.remove(entry)
            present.discard(entry.en)
            await session.delete(entry)
            deletes.add(old)
            unit_changed += 1

        added = 0
        for item in fix.get("add", []):
            if item["en"] in present:
                continue
            anchor = next((i for i, e in enumerate(entries) if e.en == item.get("after")), None)
            if anchor is None:
                continue
            example_en, example_zh = item.get("example", ["", ""])
            entry = WordEntry(
                unit_id=unit.id,
                en=item["en"],
                zh=item["zh"],
                ipa_uk=item.get("ipa", ""),
                ipa_us="",
                example_en=example_en,
                example_zh=example_zh,
                kind=WordEntryKind(item["kind"]),
            )
            session.add(entry)
            entries.insert(anchor + 1, entry)
            present.add(entry.en)
            added += 1

        if added:
            for i, entry in enumerate(entries):
                entry.sort_order = i
        changed += unit_changed + added

    if updates or deletes:
        await _fix_copies(session, updates, deletes)

    session.add(SeedRecord(name=FIX_NAME))
    await session.commit()
    if changed:
        logger.info("修正词条中英对照 %d 条", changed)
    return changed


async def _fix_copies(
    session: AsyncSession,
    updates: dict[tuple[str, str], dict[str, Any]],
    deletes: set[tuple[str, str]],
) -> None:
    names = list({en for en, _ in [*updates, *deletes]})
    for model, owner in ((HomeworkWord, "homework_id"), (TeacherWordEntry, "word_set_id")):
        rows = (await session.execute(select(model).where(model.en.in_(names)))).scalars().all()
        groups: dict[int, list[Any]] = defaultdict(list)
        for row in rows:
            groups[getattr(row, owner)].append(row)
        for owner_id, group in groups.items():
            siblings = (
                await session.execute(select(model).where(getattr(model, owner) == owner_id))
            ).scalars().all()
            present = {s.en for s in siblings}
            left = len(siblings)
            for row in group:
                key = _key(row)
                if key in deletes:
                    if left > 1:
                        await session.delete(row)
                        present.discard(row.en)
                        left -= 1
                    continue
                item = updates.get(key)
                if item is None:
                    continue
                new_en, new_zh = item["new"]
                if new_en != row.en and new_en in present:
                    continue
                if model is HomeworkWord:
                    await _rename_progress(session, owner_id, row.en, new_en, new_zh)
                present.discard(row.en)
                present.add(new_en)
                _apply(row, item)

    favorites = (
        await session.execute(select(UserWordFavorite).where(UserWordFavorite.en.in_(names)))
    ).scalars().all()
    for fav in favorites:
        item = updates.get(_key(fav))
        if item is None:
            continue
        new_en, new_zh = item["new"]
        new_key = " ".join(new_en.strip().lower().split())
        if new_key != fav.word_key:
            clash = (
                await session.execute(
                    select(UserWordFavorite.id).where(
                        UserWordFavorite.user_id == fav.user_id,
                        UserWordFavorite.word_key == new_key,
                    )
                )
            ).first()
            if clash is not None:
                continue
            fav.word_key = new_key
        fav.en, fav.zh = new_en, new_zh
        if _ipa_untouched(fav.ipa, item):
            fav.ipa = item["ipa"]
