"""为测试学生 1001 写入口语报告演示数据（近 7 天 vs 8–30 天有差异）。

可重复执行：先删除该学生在演示词表上的旧记录，再写入。
仅用于测试号 1001。
"""
from __future__ import annotations

import asyncio
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sqlalchemy import delete, select

from app.db.models import SpeakScore, User, UserRole
from app.db.session import AsyncSessionLocal


def _utc(days_ago: float) -> datetime:
    base = datetime.now(timezone.utc) - timedelta(days=days_ago)
    return base.replace(hour=10, minute=15, second=0, microsecond=0)


# (days_ago, word, score, pronunciation, fluency, integrity, wrong_count)
_ROWS: list[tuple[float, str, float, float | None, float | None, float | None, int]] = [
    # 8–30 天前：偏低、部分缺维
    (28, "apple", 62, 60, None, None, 0),
    (26, "orange", 58, 55, None, None, 0),
    (24, "music", 70, 68, 65, 72, 0),
    (22, "run", 64, 62, 60, 66, 0),
    (20, "jump", 55, 52, None, None, 1),
    (18, "book", 72, 70, 68, 74, 0),
    (16, "cat", 68, 66, 64, 70, 0),
    (14, "dog", 60, 58, 55, 62, 1),
    (12, "school", 74, 72, 70, 76, 0),
    (10, "friend", 66, 64, 62, 68, 0),
    (9, "apple", 71, 70, 68, 72, 0),
    (8.5, "beautiful", 57, 54, 50, 58, 1),
    # 近 7 天：更高、维分齐全、有上升趋势
    (6, "apple", 82, 84, 80, 85, 0),
    (5.5, "orange", 78, 80, 76, 79, 0),
    (5, "music", 85, 86, 84, 88, 0),
    (4.5, "run", 80, 82, 78, 81, 0),
    (4, "jump", 76, 78, 74, 77, 0),
    (3.5, "book", 88, 90, 86, 89, 0),
    (3, "cat", 84, 85, 83, 86, 0),
    (2.5, "dog", 79, 80, 77, 81, 0),
    (2, "school", 90, 92, 88, 91, 0),
    (1.5, "friend", 86, 87, 85, 88, 0),
    (1, "apple", 91, 93, 90, 92, 0),
    (0.8, "beautiful", 73, 75, 70, 74, 0),
    (0.5, "orange", 88, 89, 86, 90, 0),
    (0.2, "music", 93, 94, 92, 95, 0),
]

_DEMO_WORDS = sorted({w for _, w, *_ in _ROWS})


async def main() -> None:
    async with AsyncSessionLocal() as session:
        student = (
            await session.execute(
                select(User).where(
                    User.username == "1001",
                    User.role == UserRole.student,
                )
            )
        ).scalar_one_or_none()
        if student is None:
            raise SystemExit("测试学生 1001 不存在")

        await session.execute(
            delete(SpeakScore).where(
                SpeakScore.user_id == student.id,
                SpeakScore.word.in_(_DEMO_WORDS),
            )
        )
        await session.flush()

        for days_ago, word, score, pron, flu, integ, wrong in _ROWS:
            row = SpeakScore(
                user_id=student.id,
                word_set_id=None,
                word=word,
                score=score,
                pronunciation=pron,
                fluency=flu,
                integrity=integ,
                wrong_count=wrong,
            )
            session.add(row)
            await session.flush()
            row.created_at = _utc(days_ago)

        await session.commit()
        print(
            f"ok: seeded {len(_ROWS)} speak scores for 1001 "
            f"({len(_DEMO_WORDS)} words)"
        )


if __name__ == "__main__":
    asyncio.run(main())
