"""内置内容只播种一次。

以前按「表为空就补」判断，运营把教材或礼品全部删光后，服务一重启又会冒出来。
现在每种内置内容在 seed_records 里记一笔：
- 已记录：不再写入。
- 未记录但表里已有数据：这是升级前就在跑的库，只补记录，不重复写入。
- 未记录且表为空：全新库，写入内置内容并记录。
"""

from __future__ import annotations

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import SeedRecord


async def claim_first_seed(session: AsyncSession, name: str, model: type) -> bool:
    """返回 True 表示调用方应当写入内置内容。记录随调用方的事务一起提交。"""
    if await session.get(SeedRecord, name) is not None:
        return False
    session.add(SeedRecord(name=name))
    count = (await session.execute(select(func.count()).select_from(model))).scalar_one()
    return int(count or 0) == 0
