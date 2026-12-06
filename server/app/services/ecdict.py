"""ECDICT 本地英汉词典（SQLite）查询。"""

from __future__ import annotations

import logging
import re
import sqlite3
from dataclasses import dataclass
from pathlib import Path

logger = logging.getLogger(__name__)

_DB_CANDIDATES = (
    Path(__file__).resolve().parents[2] / "data" / "ecdict.db",
    Path(__file__).resolve().parents[2] / "data" / "stardict.db",
)

_TAG_LABELS = {
    "zk": "中考",
    "gk": "高考",
    "ky": "考研",
    "cet4": "四级",
    "cet6": "六级",
    "toefl": "托福",
    "ielts": "雅思",
    "gre": "GRE",
}


@dataclass(frozen=True)
class EcdictEntry:
    word: str
    phonetic: str
    meaning: str
    pos: str
    tags: str


_conn: sqlite3.Connection | None = None
_table: str | None = None
_db_path: Path | None = None


def _find_db() -> Path | None:
    for path in _DB_CANDIDATES:
        if path.is_file() and path.stat().st_size > 0:
            return path
    data_dir = Path(__file__).resolve().parents[2] / "data"
    if data_dir.is_dir():
        for path in sorted(data_dir.glob("*.db")):
            if path.name == "cici_english.db":
                continue
            if path.stat().st_size > 1_000_000:
                return path
    return None


def is_configured() -> bool:
    return _find_db() is not None


def _connect() -> tuple[sqlite3.Connection, str]:
    global _conn, _table, _db_path
    path = _find_db()
    if path is None:
        raise FileNotFoundError("ECDICT 词库未安装")
    if _conn is not None and _db_path == path and _table:
        return _conn, _table

    conn = sqlite3.connect(f"file:{path.as_posix()}?mode=ro", uri=True, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    tables = [
        row[0]
        for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name"
        ).fetchall()
    ]
    table = None
    for name in tables:
        cols = {r[1] for r in conn.execute(f"PRAGMA table_info({name})").fetchall()}
        if {"word", "translation"} <= cols or {"word", "definition"} <= cols:
            table = name
            break
    if not table:
        conn.close()
        raise RuntimeError(f"ECDICT 库结构无法识别: tables={tables}")

    _conn = conn
    _table = table
    _db_path = path
    logger.info("ecdict loaded path=%s table=%s", path, table)
    return conn, table


def _normalize_word(word: str) -> str:
    return word.strip().lower()


def _format_tags(raw: str | None) -> str:
    if not raw:
        return ""
    parts: list[str] = []
    for token in re.split(r"[\s,;/|]+", raw.strip()):
        if not token:
            continue
        parts.append(_TAG_LABELS.get(token.lower(), token))
    # 去重保序
    seen: set[str] = set()
    out: list[str] = []
    for p in parts:
        if p in seen:
            continue
        seen.add(p)
        out.append(p)
    return " / ".join(out)


def _format_meaning(translation: str | None, definition: str | None) -> str:
    text = (translation or "").strip()
    if not text:
        text = (definition or "").strip()
    if not text:
        return ""
    # ECDICT 常用 \n 分隔义项
    lines = [ln.strip() for ln in text.replace("\\n", "\n").splitlines() if ln.strip()]
    if not lines:
        return text
    # 弹层不宜过长：最多 8 条
    if len(lines) > 8:
        lines = lines[:8]
    return "\n".join(lines)


def _row_to_entry(row: sqlite3.Row) -> EcdictEntry | None:
    keys = set(row.keys())
    word = str(row["word"] if "word" in keys else "").strip()
    if not word:
        return None
    phonetic = str(row["phonetic"] if "phonetic" in keys and row["phonetic"] else "").strip()
    translation = str(row["translation"]) if "translation" in keys and row["translation"] else None
    definition = str(row["definition"]) if "definition" in keys and row["definition"] else None
    meaning = _format_meaning(translation, definition)
    if not meaning:
        return None
    pos = str(row["pos"] if "pos" in keys and row["pos"] else "").strip()
    tags = _format_tags(str(row["tag"]) if "tag" in keys and row["tag"] else "")
    if phonetic and not phonetic.startswith("/"):
        phonetic = f"/{phonetic}/"
    return EcdictEntry(word=word, phonetic=phonetic, meaning=meaning, pos=pos, tags=tags)


def lookup(word: str) -> EcdictEntry | None:
    key = _normalize_word(word)
    if not key:
        return None
    try:
        conn, table = _connect()
    except Exception as exc:  # noqa: BLE001
        logger.warning("ecdict unavailable: %s", exc)
        return None

    # 精确匹配（库内通常小写）
    row = conn.execute(
        f"SELECT * FROM {table} WHERE word = ? COLLATE NOCASE LIMIT 1",
        (key,),
    ).fetchone()
    if row is not None:
        return _row_to_entry(row)

    # 简单变形兜底：去掉常见词尾再查
    stems = []
    for suffix in ("'s", "s", "es", "ed", "ing", "ly", "er", "est"):
        if key.endswith(suffix) and len(key) > len(suffix) + 2:
            stems.append(key[: -len(suffix)])
    for stem in stems:
        row = conn.execute(
            f"SELECT * FROM {table} WHERE word = ? COLLATE NOCASE LIMIT 1",
            (stem,),
        ).fetchone()
        if row is not None:
            return _row_to_entry(row)
    return None
