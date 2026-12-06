"""Import 鲁科三上 docx files as separate textbooks named by original filename.

Usage (from server/):
  .venv/Scripts/python scripts/import_luke_grade3.py
"""

from __future__ import annotations

import asyncio
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from sqlalchemy import select

from app.db.models import Textbook, TextbookUnit, WordEntry
from app.db.session import AsyncSessionLocal, Base, engine
from app.services.content_import import (
    ImportFormat,
    extract_lines_from_bytes,
    parse_content,
    unit_match_key,
)

WORD_LIST = Path(
    os.environ.get(
        "LUKE_WORD_LIST",
        r"d:\BaiduNetdiskDownload\英语课件\26秋鲁科版三上单词正序答案（单词表）.docx",
    )
)
LESSON = Path(
    os.environ.get(
        "LUKE_LESSON",
        r"d:\BaiduNetdiskDownload\英语课件\26秋鲁科版三上课文翻译.docx",
    )
)
BOOK_SERIES = os.environ.get("LUKE_BOOK_SERIES", "鲁科版")
# legacy merged book title to remove when re-importing
LEGACY_MERGED_TITLE = os.environ.get("LUKE_LEGACY_TITLE", "鲁科版三上")


def book_title_from_file(path: Path) -> str:
    return path.stem.strip() or path.name


async def _import_parsed(session, book_id: int, parsed) -> tuple[int, int, int]:
    units = list(
        (
            await session.execute(
                select(TextbookUnit)
                .where(TextbookUnit.textbook_id == book_id)
                .order_by(TextbookUnit.sort_order, TextbookUnit.id)
            )
        )
        .scalars()
        .all()
    )
    by_key = {unit_match_key(u.title): u for u in units}
    max_sort = max((u.sort_order for u in units), default=-1)
    created = matched = entries = 0

    for unit in parsed.units:
        key = unit_match_key(unit.title)
        row = by_key.get(key)
        if row is None:
            max_sort += 1
            row = TextbookUnit(
                textbook_id=book_id,
                title=unit.title[:128],
                sort_order=max_sort,
            )
            session.add(row)
            await session.flush()
            by_key[key] = row
            created += 1
        else:
            matched += 1
            if len(unit.title) > len(row.title):
                row.title = unit.title[:128]

        from sqlalchemy import func

        sort_base = (
            await session.execute(
                select(func.coalesce(func.max(WordEntry.sort_order), -1)).where(
                    WordEntry.unit_id == row.id
                )
            )
        ).scalar_one()
        sort_base = int(sort_base) + 1
        for offset, entry in enumerate(unit.entries):
            session.add(
                WordEntry(
                    unit_id=row.id,
                    en=entry.en[:256],
                    zh=entry.zh[:256],
                    ipa_uk=entry.ipa_uk[:128],
                    ipa_us=entry.ipa_us[:128],
                    example_en=entry.example_en[:512],
                    example_zh=entry.example_zh[:512],
                    kind=entry.kind,
                    sort_order=sort_base + offset,
                )
            )
        entries += len(unit.entries)
    return created, matched, entries


async def _delete_book_hard(session, book: Textbook) -> None:
    units = list(
        (
            await session.execute(
                select(TextbookUnit).where(TextbookUnit.textbook_id == book.id)
            )
        )
        .scalars()
        .all()
    )
    for u in units:
        entries = list(
            (
                await session.execute(
                    select(WordEntry).where(WordEntry.unit_id == u.id)
                )
            )
            .scalars()
            .all()
        )
        for e in entries:
            await session.delete(e)
        await session.delete(u)
    await session.delete(book)
    await session.flush()


async def _upsert_book_from_file(
    session,
    path: Path,
    fmt: ImportFormat,
) -> None:
    title = book_title_from_file(path)
    book = (
        await session.execute(select(Textbook).where(Textbook.title == title))
    ).scalar_one_or_none()
    if book is not None:
        await _delete_book_hard(session, book)
        print(f"removed existing book title={title}")

    book = Textbook(
        title=title[:128],
        series=BOOK_SERIES,
        subtitle=f"来源文件：{path.name}",
        sort_order=0,
    )
    session.add(book)
    await session.flush()
    print(f"created book id={book.id} title={title}")

    lines = extract_lines_from_bytes(path.read_bytes(), path.name)
    parsed = parse_content(lines, fmt)
    c, m, e = await _import_parsed(session, book.id, parsed)
    print(
        f"{path.name}: format={parsed.format.value} "
        f"units+{c}/~{m} entries+{e} titles={[u.title for u in parsed.units]}"
    )


async def main() -> None:
    if not WORD_LIST.exists() or not LESSON.exists():
        raise SystemExit(f"找不到源 docx：\n- {WORD_LIST}\n- {LESSON}")

    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

    async with AsyncSessionLocal() as session:
        # Clean legacy / polluted titles from earlier imports.
        for title in {
            LEGACY_MERGED_TITLE,
            book_title_from_file(WORD_LIST),
            book_title_from_file(LESSON),
        }:
            row = (
                await session.execute(select(Textbook).where(Textbook.title == title))
            ).scalar_one_or_none()
            if row is not None:
                await _delete_book_hard(session, row)
                print(f"cleaned book: {title}")

        await _upsert_book_from_file(session, WORD_LIST, ImportFormat.word_list)
        await _upsert_book_from_file(session, LESSON, ImportFormat.lesson_dialog)
        await session.commit()
        print("done — each file is its own textbook, units localized")


if __name__ == "__main__":
    asyncio.run(main())
