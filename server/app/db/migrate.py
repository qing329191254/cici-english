"""轻量 SQLite 列补齐（create_all 不会给已有表加列）。"""

from __future__ import annotations

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection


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
