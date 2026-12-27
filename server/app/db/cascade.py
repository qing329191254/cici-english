"""按模型声明的 ondelete 手动级联。

SQLite 没开外键，CASCADE / SET NULL 不会自动执行；子表不清，父表 id 被复用后旧数据会串到新行上。
"""

from __future__ import annotations

from sqlalchemy import ColumnElement, Table, delete, select, update
from sqlalchemy.ext.asyncio import AsyncConnection, AsyncSession

from app.db.session import Base


def _children(parent: Table):
    for child in Base.metadata.sorted_tables:
        for fk in child.foreign_keys:
            if fk.column.table is parent:
                yield child, fk


async def delete_cascade(
    db: AsyncSession | AsyncConnection,
    table: Table,
    where: ColumnElement[bool],
) -> None:
    """删除 table 中满足 where 的行，并按外键声明级联删除或置空子表。"""
    for child, fk in _children(table):
        parent_keys = select(fk.column).where(where)
        ondelete = (fk.ondelete or "").upper()
        if ondelete == "CASCADE":
            await delete_cascade(db, child, fk.parent.in_(parent_keys))
        elif ondelete == "SET NULL":
            await db.execute(
                update(child).where(fk.parent.in_(parent_keys)).values({fk.parent.name: None})
            )
    await db.execute(delete(table).where(where))


async def purge_orphans(conn: AsyncConnection) -> None:
    """启动时清掉父行已不存在的子表行（历史删除遗留）。父表在前，一轮即可收敛。"""
    for child in Base.metadata.sorted_tables:
        for fk in child.foreign_keys:
            ondelete = (fk.ondelete or "").upper()
            if ondelete not in ("CASCADE", "SET NULL"):
                continue
            orphan = fk.parent.is_not(None) & fk.parent.not_in(select(fk.column))
            if ondelete == "CASCADE":
                await delete_cascade(conn, child, orphan)
            else:
                await conn.execute(
                    update(child).where(orphan).values({fk.parent.name: None})
                )
