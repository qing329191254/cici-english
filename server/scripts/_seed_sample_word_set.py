"""Create a sample teacher word set for account 2001 (if missing)."""

from __future__ import annotations

import asyncio
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sqlalchemy import select

from app.db.models import TeacherWordEntry, TeacherWordSet, User, UserRole, WordEntryKind
from app.db.session import AsyncSessionLocal

TITLE = "日常口语小词本"
ENTRIES = [
    ("hello", "你好", WordEntryKind.word, "Hello, my friend!", "你好，我的朋友！"),
    ("thank you", "谢谢", WordEntryKind.phrase, "Thank you very much.", "非常感谢。"),
    ("Nice to meet you.", "很高兴认识你。", WordEntryKind.sentence, "", ""),
]


async def main() -> None:
    async with AsyncSessionLocal() as session:
        teacher = (
            await session.execute(select(User).where(User.username == "2001"))
        ).scalar_one_or_none()
        if teacher is None or teacher.role != UserRole.teacher:
            raise SystemExit("teacher 2001 not found")

        existing = (
            await session.execute(
                select(TeacherWordSet).where(
                    TeacherWordSet.teacher_id == teacher.id,
                    TeacherWordSet.title == TITLE,
                )
            )
        ).scalar_one_or_none()
        if existing is not None:
            print(f"already exists id={existing.id} title={TITLE}")
            return

        row = TeacherWordSet(
            teacher_id=teacher.id,
            title=TITLE,
            subtitle="示例我的词集",
        )
        session.add(row)
        await session.flush()
        for i, (en, zh, kind, ex_en, ex_zh) in enumerate(ENTRIES):
            session.add(
                TeacherWordEntry(
                    word_set_id=row.id,
                    en=en,
                    zh=zh,
                    kind=kind,
                    example_en=ex_en,
                    example_zh=ex_zh,
                    sort_order=i,
                )
            )
        await session.commit()
        print(f"created id={row.id} title={TITLE} entries={len(ENTRIES)}")


if __name__ == "__main__":
    asyncio.run(main())
