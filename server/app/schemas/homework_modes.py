"""作业练习模式：老师按人勾选，学生端 Hub 只展示开放项。"""

from __future__ import annotations

ALL_HOMEWORK_MODES: tuple[str, ...] = (
    "cards",
    "speak",
    "meaningChoice",
    "zhToEn",
    "spelling",
    "listenMeaning",
    "exampleSpelling",
)

_ALLOWED = frozenset(ALL_HOMEWORK_MODES)


def normalize_modes(raw: list[str] | None) -> list[str]:
    """去重并校验；空/非法则回退为全开放。"""
    if not raw:
        return list(ALL_HOMEWORK_MODES)
    seen: set[str] = set()
    out: list[str] = []
    for item in raw:
        key = (item or "").strip()
        if key not in _ALLOWED or key in seen:
            continue
        seen.add(key)
        out.append(key)
    return out if out else list(ALL_HOMEWORK_MODES)


def modes_or_all(stored: list | str | None) -> list[str]:
    """读库字段：None/空 → 全开放（兼容旧作业）。"""
    if stored is None:
        return list(ALL_HOMEWORK_MODES)
    if isinstance(stored, str):
        import json

        try:
            stored = json.loads(stored)
        except json.JSONDecodeError:
            return list(ALL_HOMEWORK_MODES)
    if not isinstance(stored, list) or not stored:
        return list(ALL_HOMEWORK_MODES)
    return normalize_modes([str(x) for x in stored])
