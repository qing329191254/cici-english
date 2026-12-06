"""One-off helper: extract topics/scenes from Flutter practice_page.dart."""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DART = ROOT / "app" / "lib" / "pages" / "practice_page.dart"
OUT = ROOT / "server" / "app" / "db" / "practice_seed_data.json"


def main() -> None:
    text = DART.read_text(encoding="utf-8")
    topics = [
        {
            "slug": m.group(1),
            "title": m.group(2),
            "category": m.group(3),
            "focus_en": m.group(4),
        }
        for m in re.finditer(
            r"_topic\(\s*id:\s*'([^']+)'\s*,\s*title:\s*'([^']+)'\s*,\s*"
            r"category:\s*'([^']+)'\s*,\s*focusEn:\s*'([^']+)'",
            text,
        )
    ]
    scenes = [
        {
            "slug": m.group(1),
            "title": m.group(2),
            "focus_en": m.group(3),
            "ai_role": m.group(4),
            "learner_role": m.group(5),
            "ai_role_en": m.group(6),
            "learner_role_en": m.group(7),
        }
        for m in re.finditer(
            r"_scene\(\s*id:\s*'([^']+)'\s*,\s*title:\s*'([^']+)'\s*,\s*"
            r"focusEn:\s*'([^']+)'\s*,\s*aiRole:\s*'([^']+)'\s*,\s*"
            r"learnerRole:\s*'([^']+)'\s*,\s*aiRoleEn:\s*'([^']+)'\s*,\s*"
            r"learnerRoleEn:\s*'([^']+)'",
            text,
            re.S,
        )
    ]
    OUT.write_text(
        json.dumps({"topics": topics, "scenes": scenes}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"topics={len(topics)} scenes={len(scenes)} -> {OUT}")


if __name__ == "__main__":
    main()
