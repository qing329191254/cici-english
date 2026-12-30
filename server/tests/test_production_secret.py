"""生产服务 cici-api 缺少自己的 SECRET_KEY 时拒绝启动。"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from app import main
from app.core import config

REPO = Path(__file__).resolve().parents[2]


@pytest.fixture
def startup(monkeypatch: pytest.MonkeyPatch, tmp_path: Path):
    calls: list[str] = []

    async def _init_db() -> None:
        calls.append("init_db")

    cgroup = tmp_path / "cgroup"
    monkeypatch.setattr(config, "_CGROUP_FILE", cgroup)
    monkeypatch.setattr(main, "init_db", _init_db)
    monkeypatch.setattr(main, "_ensure_sqlite_dir", lambda: calls.append("mkdir"))

    async def run(secret: str, cgroups: str | None) -> None:
        monkeypatch.setattr(config.settings, "secret_key", secret)
        if cgroups is None:
            cgroup.unlink(missing_ok=True)
        else:
            cgroup.write_text(cgroups, encoding="utf-8")
        async with main.lifespan(main.app):
            calls.append("serving")

    return run, calls


V1 = "13:rdma:/\n12:pids:/system.slice/cici-api.service\n1:name=systemd:/system.slice/cici-api.service\n"
V2 = "0::/system.slice/cici-api.service\n"


@pytest.mark.parametrize("cgroups", [V1, V2])
@pytest.mark.parametrize(
    "secret",
    ["", "   ", "change-me-in-production", " change-me-in-production ",
     "replace-with-a-long-random-string", "test-secret-for-pytest", "ui-e2e-local-secret"],
)
async def test_production_refuses_public_secret(startup, cgroups: str, secret: str) -> None:
    run, calls = startup
    with pytest.raises(RuntimeError, match="SECRET_KEY"):
        await run(secret, cgroups)
    assert calls == []


@pytest.mark.parametrize("cgroups", [V1, V2])
async def test_production_starts_with_own_secret(startup, cgroups: str) -> None:
    run, calls = startup
    await run("x" * 64, cgroups)
    assert calls == ["mkdir", "init_db", "serving"]


@pytest.mark.parametrize(
    "cgroups",
    [None, "", "0::/user.slice/user-1000.slice/session-1.scope\n",
     "0::/system.slice/actions.runner.service\n", "0::/system.slice/my-cici-api.service\n"],
)
async def test_local_and_ci_keep_default_secret(startup, cgroups: str | None) -> None:
    run, calls = startup
    await run(config.DEFAULT_SECRET_KEY, cgroups)
    assert calls == ["mkdir", "init_db", "serving"]


def test_missing_env_falls_back_to_rejected_default(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("SECRET_KEY", raising=False)
    secret = config.Settings(_env_file=None).secret_key
    assert secret in config._PUBLIC_SECRET_KEYS


def test_repo_secret_placeholders_are_rejected() -> None:
    sources = [
        REPO / "deploy" / "env.production.example",
        REPO / "server" / ".env.example",
        REPO / "server" / "tests" / "conftest.py",
        REPO / "server" / "scripts" / "run_ui_test_api.py",
    ]
    for path in sources:
        found = re.findall(r"""SECRET_KEY["']?\]?\s*(?:=|,)\s*["']?([\w-]+)""", path.read_text(encoding="utf-8"))
        assert found, path
        assert set(found) <= config._PUBLIC_SECRET_KEYS, path


def test_production_unit_matches_deploy() -> None:
    unit = config._PRODUCTION_UNIT
    assert (REPO / "deploy" / unit).is_file()
    assert f"/etc/systemd/system/{unit}" in (REPO / "deploy" / "setup.sh").read_text(encoding="utf-8")
