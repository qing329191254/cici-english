"""测试环境不能带上本机 .env 里的第三方密钥。"""

import os
import subprocess
import sys
from pathlib import Path

from app.core.config import settings

_FIELDS = (
    "oss_access_key_id",
    "oss_access_key_secret",
    "aicontent_app_id",
    "aicontent_app_secret",
    "volc_ark_api_key",
    "volc_speech_api_key",
    "asc_issuer_id",
    "asc_key_id",
    "asc_private_key_path",
)


def test_pytest_has_no_third_party_credentials() -> None:
    for name in _FIELDS:
        assert getattr(settings, name) == "", name


def test_ui_test_api_has_no_third_party_credentials() -> None:
    server = Path(__file__).resolve().parents[1]
    env = {**os.environ, "UI_E2E_PORT": "8099", "UI_E2E_RESET_DB": "0"}
    env.update({name.upper(): "leaked" for name in _FIELDS})
    code = (
        "import runpy; runpy.run_path('scripts/run_ui_test_api.py');"
        "from app.core.config import settings;"
        f"print([n for n in {_FIELDS!r} if getattr(settings, n)])"
    )
    out = subprocess.run(
        [sys.executable, "-c", code],
        cwd=server,
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
    )
    assert out.returncode == 0, out.stderr
    assert out.stdout.strip().splitlines()[-1] == "[]"
