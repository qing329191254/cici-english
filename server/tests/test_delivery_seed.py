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
