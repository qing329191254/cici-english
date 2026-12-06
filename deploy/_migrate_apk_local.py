"""One-shot: copy current Android APK from OSS to local fixed path (overwrite)."""
from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import create_engine, text

import sys

SERVER_ROOT = Path("/opt/cici-english/server")
os.chdir(SERVER_ROOT)
sys.path.insert(0, str(SERVER_ROOT))

from app.core import oss  # noqa: E402
from app.core.config import settings  # noqa: E402

engine = create_engine(settings.database_url.replace("sqlite+aiosqlite", "sqlite"))
with engine.connect() as conn:
    row = conn.execute(
        text("select apk_key from app_release_configs where platform='android'")
    ).fetchone()

key = (row[0] if row else None) or ""
dest = Path("data/apk/cici-android.apk")
dest.parent.mkdir(parents=True, exist_ok=True)

if dest.is_file():
    print("local_apk_exists", dest.stat().st_size)
elif key.startswith("local:"):
    print("marked_local_but_missing")
elif key and oss.is_configured():
    print("migrating", key)
    chunks, _, _length = oss.iter_object(key)
    tmp = dest.with_suffix(".apk.migrating")
    with tmp.open("wb") as f:
        for chunk in chunks:
            f.write(chunk)
    tmp.replace(dest)
    with engine.begin() as conn:
        conn.execute(
            text(
                "update app_release_configs set apk_key=:k where platform='android'"
            ),
            {"k": "local:cici-android.apk"},
        )
    print("migrated", dest.stat().st_size)
    try:
        oss.delete_object(key)
        print("deleted_old_oss")
    except Exception as exc:  # noqa: BLE001
        print("oss_delete_skip", exc)
else:
    print("nothing_to_migrate", repr(key))
