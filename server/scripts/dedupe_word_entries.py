"""Remove duplicate WordEntry rows within the same unit (keep earliest id)."""

from __future__ import annotations

import asyncio
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sqlalchemy import select

from app.db.models import Textbook, TextbookUnit, WordEntry
from app.db.session import AsyncSessionLocal


def _en_key(en: str) -> str:
    return re.sub(r"\s+", " ", en.strip().lower())


async def main() -> None:
    removed = 0
    units_touched = 0
    async with AsyncSessionLocal() as session:
        units = list((await session.execute(select(TextbookUnit))).scalars().all())
        for unit in units:
            entries = list(
                (
                    await session.execute(
                        select(WordEntry)
                        .where(WordEntry.unit_id == unit.id)
                        .order_by(WordEntry.sort_order, WordEntry.id)
                    )
                )
                .scalars()
                .all()
            )
            seen: set[str] = set()
            unit_removed = 0
            for row in entries:
                key = _en_key(row.en or "")
                if not key:
                    continue
                if key in seen:
                    await session.delete(row)
                    removed += 1
                    unit_removed += 1
                else:
                    seen.add(key)
            if unit_removed:
                units_touched += 1
                book = (
                    await session.execute(
                        select(Textbook).where(Textbook.id == unit.textbook_id)
                    )
                ).scalar_one_or_none()
                title = book.title if book else "?"
                print(f"- {title} / {unit.title}: removed {unit_removed}")
        await session.commit()
    print(f"done: removed {removed} duplicates across {units_touched} units")


if __name__ == "__main__":
    asyncio.run(main())
