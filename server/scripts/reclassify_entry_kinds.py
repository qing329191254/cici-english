"""Re-run infer_kind on existing WordEntry rows (fix sentence-for-all dialog import)."""

from __future__ import annotations

import asyncio
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sqlalchemy import select

from app.db.models import WordEntry
from app.db.session import AsyncSessionLocal
from app.services.content_import import infer_kind


async def main() -> None:
    changed = 0
    async with AsyncSessionLocal() as session:
        rows = list((await session.execute(select(WordEntry))).scalars().all())
        for row in rows:
            want = infer_kind(row.en or "")
            cur = row.kind.value if hasattr(row.kind, "value") else str(row.kind)
            if cur != want.value:
                print(f"{row.en!r}: {cur} -> {want.value}")
                row.kind = want
                changed += 1
        await session.commit()
    print(f"done: updated {changed} / {len(rows)} entries")


if __name__ == "__main__":
    asyncio.run(main())
