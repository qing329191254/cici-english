import logging

from sqlalchemy import select

from app.core.config import settings
from app.core.security import hash_password
from app.db.models import AppReleaseConfig, User, UserRole
from app.db.game_seed import ensure_game_catalog_seed
from app.db.cascade import purge_orphans
from app.db.gloss_fix import apply_gloss_fix
from app.db.ipa_backfill import apply_ipa_backfill
from app.db.migrate import ensure_schema_patches
from app.db.mine_seed import ensure_mine_seed
from app.db.practice_seed import ensure_practice_seed
from app.db.session import AsyncSessionLocal, Base, engine
from app.services.points_rules import ensure_points_settings

logger = logging.getLogger(__name__)

_DEMO_USERS = (
    ("1001", UserRole.student, "测试学生"),
    ("2001", UserRole.teacher, "测试老师"),
)


async def init_db() -> None:
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
        if settings.database_url.startswith("sqlite"):
            await ensure_schema_patches(conn)
            await purge_orphans(conn)

    async with AsyncSessionLocal() as session:
        result = await session.execute(
            select(User).where(User.username == settings.admin_username)
        )
        admin = result.scalar_one_or_none()
        if admin is None and not settings.admin_password:
            logger.warning("未设置 ADMIN_PASSWORD，跳过创建管理员账号；请写入 server/.env 后重启")
        elif admin is None:
            session.add(
                User(
                    username=settings.admin_username,
                    password_hash=hash_password(settings.admin_password),
                    role=UserRole.admin,
                    nickname="运营管理员",
                    points=0,
                    is_active=True,
                )
            )

        demo_users = _DEMO_USERS if settings.seed_demo_accounts else ()
        for username, role, nickname in demo_users:
            exists = await session.execute(select(User).where(User.username == username))
            if exists.scalar_one_or_none() is None:
                session.add(
                    User(
                        username=username,
                        password_hash=hash_password("123456"),
                        role=role,
                        nickname=nickname,
                        points=0,
                        is_active=True,
                    )
                )

        for platform in ("android", "ios"):
            exists = await session.execute(
                select(AppReleaseConfig).where(AppReleaseConfig.platform == platform)
            )
            if exists.scalar_one_or_none() is None:
                marker = "1" if platform == "ios" else "1.0.0"
                session.add(
                    AppReleaseConfig(
                        platform=platform,
                        latest_version=marker,
                        min_version=marker,
                        download_url="",
                        title="发现新版本",
                        changelog="",
                        enabled=False,
                    )
                )

        await ensure_points_settings(session)
        await session.commit()
        await ensure_practice_seed(session)
        await ensure_game_catalog_seed(session)
        await ensure_mine_seed(session)
        await apply_ipa_backfill(session)
        await apply_gloss_fix(session)
