"""一次性给已导入的鲁科 6–9 年级单词补英式音标。

数据来自客户原文音标，原文没有的取自词典。只改当时没有音标、
或仍是旧词典写法的词条，运营后来手动改过的不动。
"""

from __future__ import annotations

import json
import logging
from pathlib import Path

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    HomeworkWord,
    SeedRecord,
    TeacherWordEntry,
    Textbook,
    TextbookUnit,
    WordEntry,
    WordEntryKind,
)

logger = logging.getLogger(__name__)

BACKFILL_NAME = "ipa_backfill_luke_6_9"


def load_backfill_data() -> dict[str, dict[str, dict[str, str | list[str]]]]:
    path = Path(__file__).with_name("ipa_backfill_data.json")
    return json.loads(path.read_text(encoding="utf-8"))


def _pair(value: str | list[str]) -> tuple[str, str]:
    if isinstance(value, str):
        return "", value
    return value[0], value[1]


async def apply_ipa_backfill(
    session: AsyncSession,
    data: dict[str, dict[str, dict[str, str | list[str]]]] | None = None,
) -> int:
    """执行一次补全，返回改动的教材词条数。"""
    if await session.get(SeedRecord, BACKFILL_NAME) is not None:
        return 0
    data = load_backfill_data() if data is None else data
    rows = (
        await session.execute(
            select(WordEntry, Textbook.title, TextbookUnit.title)
            .join(TextbookUnit, TextbookUnit.id == WordEntry.unit_id)
            .join(Textbook, Textbook.id == TextbookUnit.textbook_id)
            .where(Textbook.title.in_(list(data)), WordEntry.kind == WordEntryKind.word)
        )
    ).all()

    copies: dict[tuple[str, str, str], str] = {}
    changed = 0
    for entry, book, unit in rows:
        value = data.get(book, {}).get(unit, {}).get(entry.en)
        if value is None or (entry.ipa_us or "").strip():
            continue
        old, new = _pair(value)
        if (entry.ipa_uk or "") != old or old == new:
            continue
        entry.ipa_uk = new
        copies.setdefault((entry.en, entry.zh or "", old), new)
        changed += 1

    if copies:
        for model in (HomeworkWord, TeacherWordEntry):
            for row in (
                await session.execute(select(model).where(model.kind == WordEntryKind.word))
            ).scalars():
                if (row.ipa_us or "").strip():
                    continue
                new = copies.get((row.en, row.zh or "", row.ipa_uk or ""))
                if new:
                    row.ipa_uk = new

    session.add(SeedRecord(name=BACKFILL_NAME))
    await session.commit()
    if changed:
        logger.info("补全英式音标 %d 条", changed)
    return changed
