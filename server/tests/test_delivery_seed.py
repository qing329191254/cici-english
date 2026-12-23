"""生产种子：不开开关时，启动不补建测试号和示例数据。"""

from __future__ import annotations

from pathlib import Path

import pytest
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

import app.db.init_db as init_module
from app.core.config import settings
from app.db.models import Homework, PointsLedger, TeacherWordSet, User


async def _counts(session_factory: async_sessionmaker[AsyncSession]) -> dict[str, object]:
    async with session_factory() as session:
        usernames = set((await session.execute(select(User.username))).scalars())

        async def count(model: type) -> int:
            return int(
                (await session.execute(select(func.count()).select_from(model))).scalar_one()
            )

        return {
            "usernames": usernames,
            "homework": await count(Homework),
            "word_sets": await count(TeacherWordSet),
            "ledger": await count(PointsLedger),
        }


async def _init_isolated(
    db_path: Path, monkeypatch: pytest.MonkeyPatch, *, seed: bool
) -> async_sessionmaker[AsyncSession]:
    engine = create_async_engine(f"sqlite+aiosqlite:///{db_path.as_posix()}")
    factory = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    monkeypatch.setattr(init_module, "engine", engine)
    monkeypatch.setattr(init_module, "AsyncSessionLocal", factory)
    monkeypatch.setattr(settings, "seed_demo_accounts", seed)
    await init_module.init_db()
    return factory


async def test_production_startup_does_not_create_demo_accounts(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    factory = await _init_isolated(tmp_path / "prod.db", monkeypatch, seed=False)
    try:
        counts = await _counts(factory)
        assert counts["usernames"] == {settings.admin_username}
        assert counts["homework"] == 0
        assert counts["word_sets"] == 0
        assert counts["ledger"] == 0

        await init_module.init_db()
        assert await _counts(factory) == counts
    finally:
        await init_module.engine.dispose()


async def test_no_admin_is_created_without_configured_password(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(settings, "admin_password", "")
    factory = await _init_isolated(tmp_path / "nopass.db", monkeypatch, seed=False)
    try:
        assert (await _counts(factory))["usernames"] == set()
    finally:
        await init_module.engine.dispose()


async def test_deleted_builtin_content_does_not_come_back_on_restart(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from sqlalchemy import delete

    from app.db.models import (
        MallGift,
        PracticeCategory,
        PracticeTopic,
        Textbook,
        TextbookUnit,
        WordEntry,
    )

    async def counts(factory: async_sessionmaker[AsyncSession]) -> tuple[int, ...]:
        async with factory() as session:
            out = []
            for model in (Textbook, MallGift, PracticeCategory, PracticeTopic):
                out.append(
                    int(
                        (
                            await session.execute(select(func.count()).select_from(model))
                        ).scalar_one()
                    )
                )
            return tuple(out)

    factory = await _init_isolated(tmp_path / "builtin.db", monkeypatch, seed=False)
    try:
        books, gifts, cats, topics = await counts(factory)
        assert books > 0 and gifts > 0 and cats > 0 and topics > 0

        # 升级前就在跑的库：已有内置内容但还没有播种记录，重启只补记录、不重复写入
        from app.db.models import SeedRecord

        async with factory() as session:
            await session.execute(delete(SeedRecord))
            await session.commit()
        await init_module.init_db()
        assert await counts(factory) == (books, gifts, cats, topics)

        async with factory() as session:
            # 与后台删除接口一致，逐层删掉子表
            await session.execute(delete(PracticeTopic))
            await session.execute(delete(PracticeCategory))
            await session.execute(delete(WordEntry))
            await session.execute(delete(TextbookUnit))
            await session.execute(delete(Textbook))
            await session.execute(delete(MallGift))
            await session.commit()
        assert await counts(factory) == (0, 0, 0, 0)

        await init_module.init_db()
        assert await counts(factory) == (0, 0, 0, 0)
    finally:
        await init_module.engine.dispose()


async def test_demo_seed_switch_creates_test_accounts_for_local_and_tests(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    factory = await _init_isolated(tmp_path / "local.db", monkeypatch, seed=True)
    try:
        counts = await _counts(factory)
        assert {"1001", "2001"} <= counts["usernames"]  # type: ignore[operator]
        assert counts["homework"] == 2
        assert counts["word_sets"] == 1
    finally:
        await init_module.engine.dispose()
