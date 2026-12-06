import sqlite3
from pathlib import Path

p = Path("/opt/cici-english/server/data/cici_english.db")
print("db_exists", p.exists())
cols = [r[1] for r in sqlite3.connect(str(p)).execute("PRAGMA table_info(homework_progress)")]
print("cols", cols)
print("has_allowed_modes", "allowed_modes" in cols)
