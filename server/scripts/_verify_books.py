import asyncio

from sqlalchemy import func, select

from app.db.models import Textbook, TextbookUnit, WordEntry
from app.db.session import AsyncSessionLocal


async def main() -> None:
    async with AsyncSessionLocal() as s:
        books = (await s.execute(select(Textbook).order_by(Textbook.id))).scalars().all()
        for b in books:
            units = (
                await s.execute(
                    select(func.count())
                    .select_from(TextbookUnit)
                    .where(TextbookUnit.textbook_id == b.id)
                )
            ).scalar_one()
            entries = (
                await s.execute(
                    select(func.count())
                    .select_from(WordEntry)
                    .join(TextbookUnit, WordEntry.unit_id == TextbookUnit.id)
                    .where(TextbookUnit.textbook_id == b.id)
                )
            ).scalar_one()
            print(f"{b.id}\t{b.title}\tunits={units}\tentries={entries}")


if __name__ == "__main__":
    asyncio.run(main())
