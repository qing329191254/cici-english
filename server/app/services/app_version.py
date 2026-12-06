from __future__ import annotations

import re


_VERSION_CHUNK = re.compile(r"^(\d+)")
_BUILD_ONLY = re.compile(r"^\d+$")


def normalize_version(raw: str) -> str:
    text = (raw or "").strip()
    if not text:
        return "0.0.0"
    # 1.2.3+45 / 1.2.3-beta → 1.2.3
    text = text.split("+", 1)[0].split("-", 1)[0].strip()
    return text or "0.0.0"


def version_tuple(raw: str) -> tuple[int, int, int]:
    core = normalize_version(raw)
    parts: list[int] = []
    for chunk in core.split("."):
        match = _VERSION_CHUNK.match(chunk.strip())
        parts.append(int(match.group(1)) if match else 0)
        if len(parts) >= 3:
            break
    while len(parts) < 3:
        parts.append(0)
    return parts[0], parts[1], parts[2]


def compare_versions(a: str, b: str) -> int:
    """返回 -1 / 0 / 1，对应 a<b / a==b / a>b。"""
    ta, tb = version_tuple(a), version_tuple(b)
    if ta < tb:
        return -1
    if ta > tb:
        return 1
    return 0


def parse_build(raw: str) -> int | None:
    text = (raw or "").strip()
    if not _BUILD_ONLY.match(text):
        return None
    try:
        value = int(text)
    except ValueError:
        return None
    if value < 0:
        return None
    return value


def compare_builds(a: str, b: str) -> int:
    """构建号比较；非法输入按 0 处理。"""
    ba = parse_build(a) or 0
    bb = parse_build(b) or 0
    if ba < bb:
        return -1
    if ba > bb:
        return 1
    return 0


def resolve_update(
    *,
    current: str,
    latest: str,
    minimum: str,
    enabled: bool,
    download_url: str,
    compare_by: str = "version",
) -> str:
    """返回 none / optional / forced。"""
    if not enabled:
        return "none"
    url = (download_url or "").strip()
    if not url:
        return "none"

    compare = compare_builds if compare_by == "build" else compare_versions
    if compare(current, latest) >= 0:
        return "none"
    if compare(current, minimum) < 0:
        return "forced"
    return "optional"
