import asyncio

from sqlalchemy import func, select

from app.db.models import Textbook, TextbookUnit, WordEntry
from app.db.session import AsyncSessionLocal


async def main() -> None:
    async with AsyncSessionLocal() as s:
        books = (
            await s.execute(select(Textbook).order_by(Textbook.id))
        ).scalars().all()
        for b in books:
            print(f"BOOK {b.id} {b.title}")
            units = (
                await s.execute(
                    select(TextbookUnit)
                    .where(TextbookUnit.textbook_id == b.id)
                    .order_by(TextbookUnit.sort_order, TextbookUnit.id)
                )
            ).scalars().all()
            for u in units:
                kinds = dict(
                    (
                        await s.execute(
                            select(WordEntry.kind, func.count())
                            .where(WordEntry.unit_id == u.id)
                            .group_by(WordEntry.kind)
                        )
                    ).all()
                )
                total = sum(kinds.values())
                kind_txt = {k.value: v for k, v in kinds.items()}
                print(f"  {u.id}\t{u.title}\t{total}\t{kind_txt}")


if __name__ == "__main__":
    asyncio.run(main())
