"""TestFlight 构建保活：最新有效构建上传满 N 天就触发 Codemagic 重新打包。

只读 App Store Connect（只读 Key），触发走 Codemagic REST API。
任何时候有人打过包，最新构建时间自然刷新，天数自动重新计算。
"""

from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

import jwt

ASC = "https://api.appstoreconnect.apple.com"
CM = "https://api.codemagic.io"
BUSY_STATES = {"queued", "preparing", "fetching", "building", "testing", "publishing", "finishing"}


def env(name: str, default: str | None = None) -> str:
    val = os.environ.get(name, default)
    if val is None or not val.strip():
        sys.exit(f"缺少环境变量 {name}")
    return val.strip()


def http(method: str, url: str, headers: dict, body: dict | None = None) -> dict:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=40) as resp:
            raw = resp.read().decode()
    except urllib.error.HTTPError as exc:
        sys.exit(f"{method} {url} -> HTTP {exc.code}: {exc.read().decode()[:300]}")
    return json.loads(raw) if raw else {}


def asc_token() -> str:
    key = open(env("ASC_KEY_PATH"), encoding="utf-8").read()
    now = int(time.time())
    return jwt.encode(
        {"iss": env("ASC_ISSUER_ID"), "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        key,
        algorithm="ES256",
        headers={"kid": env("ASC_KEY_ID")},
    )


def latest_valid_build_age_days() -> float | None:
    data = http(
        "GET",
        f"{ASC}/v1/builds?filter[app]={env('ASC_APP_ID')}&sort=-uploadedDate&limit=20",
        {"Authorization": f"Bearer {asc_token()}"},
    )
    for item in data.get("data", []):
        attrs = item["attributes"]
        if attrs.get("expired") or attrs.get("processingState") != "VALID":
            continue
        uploaded = datetime.fromisoformat(attrs["uploadedDate"])
        return (datetime.now(timezone.utc) - uploaded).total_seconds() / 86400
    return None


def codemagic_busy(headers: dict) -> bool:
    data = http("GET", f"{CM}/builds?appId={env('CM_APP_ID')}", headers)
    for b in data.get("builds", [])[:5]:
        if str(b.get("status", "")).lower() in BUSY_STATES:
            return True
    return False


def main() -> None:
    threshold = float(os.environ.get("KEEPALIVE_DAYS", "80"))
    dry_run = os.environ.get("DRY_RUN", "").lower() in {"1", "true", "yes"}
    age = latest_valid_build_age_days()

    if age is None:
        print("没有任何有效的 TestFlight 构建，需要打包")
    else:
        print(f"最新有效构建已上传 {age:.1f} 天，阈值 {threshold:.0f} 天")
        if age < threshold:
            print("还没到时间，跳过")
            return

    cm_headers = {"x-auth-token": env("CM_API_TOKEN"), "Content-Type": "application/json"}
    if codemagic_busy(cm_headers):
        print("Codemagic 上已有构建在进行中，本次不重复触发")
        return
    if dry_run:
        print("DRY_RUN：应当触发 Codemagic，但未实际触发")
        return

    resp = http(
        "POST",
        f"{CM}/builds",
        cm_headers,
        {
            "appId": env("CM_APP_ID"),
            "workflowId": env("CM_WORKFLOW_ID", "ios-testflight"),
            "branch": env("CM_BRANCH", "master"),
        },
    )
    print("已触发 Codemagic 构建：", resp.get("buildId", resp))


if __name__ == "__main__":
    main()
