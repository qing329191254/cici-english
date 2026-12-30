"""轻量 SQLite 列补齐（create_all 不会给已有表加列）。"""

from __future__ import annotations

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app.db.models import MallOrder


async def ensure_schema_patches(conn: AsyncConnection) -> None:
    await _ensure_column(
        conn,
        table="users",
        column="presence_status",
        ddl="ALTER TABLE users ADD COLUMN presence_status VARCHAR(16) DEFAULT 'offline'",
    )
    await _ensure_column(
        conn,
        table="users",
        column="last_seen_at",
        ddl="ALTER TABLE users ADD COLUMN last_seen_at TIMESTAMP",
    )
    await _ensure_column(
        conn,
        table="users",
        column="age",
        ddl="ALTER TABLE users ADD COLUMN age INTEGER",
    )
    await _ensure_column(
        conn,
        table="users",
        column="avatar_preset",
        ddl="ALTER TABLE users ADD COLUMN avatar_preset VARCHAR(32) DEFAULT ''",
    )
    await _ensure_column(
        conn,
        table="users",
        column="avatar_key",
        ddl="ALTER TABLE users ADD COLUMN avatar_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="speak_scores",
        column="pronunciation",
        ddl="ALTER TABLE speak_scores ADD COLUMN pronunciation FLOAT",
    )
    await _ensure_column(
        conn,
        table="speak_scores",
        column="fluency",
        ddl="ALTER TABLE speak_scores ADD COLUMN fluency FLOAT",
    )
    await _ensure_column(
        conn,
        table="speak_scores",
        column="integrity",
        ddl="ALTER TABLE speak_scores ADD COLUMN integrity FLOAT",
    )
    await _ensure_column(
        conn,
        table="mall_gifts",
        column="icon_key",
        ddl="ALTER TABLE mall_gifts ADD COLUMN icon_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="users",
        column="token_version",
        ddl="ALTER TABLE users ADD COLUMN token_version INTEGER DEFAULT 0",
    )
    await _ensure_column(
        conn,
        table="users",
        column="token_revoke_reason",
        ddl="ALTER TABLE users ADD COLUMN token_revoke_reason VARCHAR(32)",
    )
    await _ensure_column(
        conn,
        table="homework_progress",
        column="allowed_modes",
        ddl="ALTER TABLE homework_progress ADD COLUMN allowed_modes JSON",
    )
    await _ensure_column(
        conn,
        table="homework_progress",
        column="submit_points_awarded",
        ddl="ALTER TABLE homework_progress ADD COLUMN submit_points_awarded BOOLEAN DEFAULT 0",
    )
    await _ensure_column(
        conn,
        table="app_release_configs",
        column="apk_key",
        ddl="ALTER TABLE app_release_configs ADD COLUMN apk_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="word_entries",
        column="image_key",
        ddl="ALTER TABLE word_entries ADD COLUMN image_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="teacher_word_entries",
        column="image_key",
        ddl="ALTER TABLE teacher_word_entries ADD COLUMN image_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="homework_words",
        column="image_key",
        ddl="ALTER TABLE homework_words ADD COLUMN image_key VARCHAR(512)",
    )
    await _ensure_column(
        conn,
        table="homework_word_mastery",
        column="speak_waived",
        ddl="ALTER TABLE homework_word_mastery ADD COLUMN speak_waived BOOLEAN DEFAULT 0",
    )
    for column in ("choice_first_correct", "spell_first_correct"):
        await _ensure_column(
            conn,
            table="homework_word_mastery",
            column=column,
            ddl=f"ALTER TABLE homework_word_mastery ADD COLUMN {column} BOOLEAN",
        )
    await _rebuild_mall_orders_with_nullable_user(conn)
    await _ensure_column(
        conn,
        table="mall_orders",
        column="user_username",
        ddl="ALTER TABLE mall_orders ADD COLUMN user_username VARCHAR(64) NOT NULL DEFAULT ''",
    )
    await _ensure_column(
        conn,
        table="mall_orders",
        column="user_nickname",
        ddl="ALTER TABLE mall_orders ADD COLUMN user_nickname VARCHAR(64) NOT NULL DEFAULT ''",
    )
    await conn.execute(
        text(
            """
            UPDATE mall_orders SET
              user_username = (SELECT u.username FROM users u WHERE u.id = mall_orders.user_id),
              user_nickname = (
                SELECT COALESCE(NULLIF(u.nickname, ''), u.username)
                FROM users u WHERE u.id = mall_orders.user_id
              )
            WHERE user_username = ''
              AND user_id IN (SELECT id FROM users)
            """
        )
    )


async def _rebuild_mall_orders_with_nullable_user(conn: AsyncConnection) -> None:
    """旧库 mall_orders.user_id 是 NOT NULL，SQLite 改不了约束，只能重建表。"""
    rows = (
        await conn.execute(text("PRAGMA table_info(mall_orders)"))
    ).mappings().all()
    user_col = next((r for r in rows if r["name"] == "user_id"), None)
    if user_col is None or not user_col["notnull"]:
        return

    old_cols = [r["name"] for r in rows]
    await conn.execute(text("ALTER TABLE mall_orders RENAME TO mall_orders_old"))
    indexes = (
        await conn.execute(text("PRAGMA index_list(mall_orders_old)"))
    ).mappings().all()
    for idx in indexes:
        if idx["origin"] == "c":
            await conn.execute(text(f'DROP INDEX IF EXISTS "{idx["name"]}"'))
    await conn.run_sync(lambda sync_conn: MallOrder.__table__.create(sync_conn))
    new_cols = {c.name for c in MallOrder.__table__.columns}
    shared = ", ".join(f'"{c}"' for c in old_cols if c in new_cols)
    await conn.execute(
        text(f"INSERT INTO mall_orders ({shared}) SELECT {shared} FROM mall_orders_old")
    )
    await conn.execute(text("DROP TABLE mall_orders_old"))


async def _ensure_column(
    conn: AsyncConnection, *, table: str, column: str, ddl: str
) -> None:
    rows = (
        await conn.execute(text(f"PRAGMA table_info({table})"))
    ).mappings().all()
    names = {r["name"] for r in rows}
    if not names:
        return
    if column not in names:
        await conn.execute(text(ddl))
