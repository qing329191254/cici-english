"""线上 Nginx 配置：/api/ 的 JSON 走 gzip，且发版会把仓库配置装到 /etc/nginx。"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
DEPLOY = REPO / "deploy"
WORKFLOW = REPO / ".github" / "workflows" / "deploy-ecs.yml"


def _location_blocks(conf: str, prefix: str) -> list[str]:
    blocks: list[str] = []
    for m in re.finditer(r"location\s+" + re.escape(prefix) + r"\s*\{", conf):
        depth = 0
        for i in range(m.end() - 1, len(conf)):
            if conf[i] == "{":
                depth += 1
            elif conf[i] == "}":
                depth -= 1
                if depth == 0:
                    blocks.append(conf[m.end() : i])
                    break
    return blocks


def _directives(block: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for raw in block.splitlines():
        line = raw.split("#", 1)[0].strip().rstrip(";").strip()
        if not line:
            continue
        name, _, value = line.partition(" ")
        out[name] = value.strip()
    return out


@pytest.mark.parametrize(
    ("conf_name", "server_blocks"),
    [("nginx.conf", 1), ("nginx-ssl.conf", 2)],
)
def test_api_location_gzips_json(conf_name: str, server_blocks: int):
    conf = (DEPLOY / conf_name).read_text(encoding="utf-8")
    blocks = _location_blocks(conf, "/api/")
    assert len(blocks) == server_blocks
    for block in blocks:
        d = _directives(block)
        assert d.get("gzip") == "on"
        assert d.get("gzip_proxied") == "any"
        types = d.get("gzip_types", "").split()
        assert "application/json" in types
        # APK / 媒体流是二进制，不应被压缩
        assert "application/vnd.android.package-archive" not in types
        assert "application/octet-stream" not in types
        assert "proxy_set_header Upgrade $http_upgrade" in block


def test_deploy_workflow_installs_repo_nginx_conf():
    wf = WORKFLOW.read_text(encoding="utf-8")
    step = wf.split("- name: Reload nginx + health check", 1)[1].split("- name:", 1)[0]
    assert "/opt/cici-english/deploy/nginx-ssl.conf" in step
    assert "/opt/cici-english/deploy/nginx.conf" in step
    assert "/etc/nginx/conf.d/cici-api.conf" in step
    install = step.index('cp "$conf_src" "$conf_dst"')
    check = step.index("nginx -t", install)
    reload_ = step.index("systemctl reload nginx", check)
    assert install < check < reload_
    # nginx -t 失败要还原旧配置，不能带着坏配置退出
    assert "cp -a /tmp/cici-api.conf.bak" in step
