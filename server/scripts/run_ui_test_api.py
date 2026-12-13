"""Start a local API for UI e2e tests on an isolated SQLite database.

Never point UI tests at production: student/teacher login bumps token_version
and kicks the live session.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

SERVER_ROOT = Path(__file__).resolve().parents[1]
TMP_DIR = SERVER_ROOT / "tests" / ".tmp"
TMP_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH = (TMP_DIR / "ui_e2e.db").resolve()

if os.environ.get("UI_E2E_RESET_DB", "1") == "1" and DB_PATH.exists():
    DB_PATH.unlink()

os.environ["DATABASE_URL"] = f"sqlite+aiosqlite:///{DB_PATH.as_posix()}"
os.environ.setdefault("OSS_USE_INTERNAL", "false")
os.environ.setdefault("SECRET_KEY", "ui-e2e-local-secret")
os.environ.setdefault("DEBUG", "true")
os.environ.setdefault("PUBLIC_BASE_URL", "http://127.0.0.1:8000")

if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))

import uvicorn  # noqa: E402

if __name__ == "__main__":
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000, reload=False)
