from __future__ import annotations

import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path

db = Path(__file__).resolve().parents[1] / "data" / "cici_english.db"
c = sqlite3.connect(db)
uid = c.execute("select id from users where username='1001'").fetchone()[0]
now = datetime.now(timezone.utc)
c7 = (now - timedelta(days=7)).isoformat()
c30 = (now - timedelta(days=30)).isoformat()
print("7d", c.execute(
    "select count(*), round(avg(score),1) from speak_scores where user_id=? and created_at>=?",
    (uid, c7),
).fetchone())
print("30d", c.execute(
    "select count(*), round(avg(score),1) from speak_scores where user_id=? and created_at>=?",
    (uid, c30),
).fetchone())
print("fluency_rows", c.execute(
    "select count(*) from speak_scores where user_id=? and fluency is not null",
    (uid,),
).fetchone()[0])
