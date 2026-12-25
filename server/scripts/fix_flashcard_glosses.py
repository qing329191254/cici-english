"""Recalculate flashcard glosses that were auto-filled from ECDICT.

Only updates 闪卡 textbooks, and homework copies that still carry the old gloss.
Does not touch 鲁科 customer word lists.

Usage (from server/):
  .venv/Scripts/python scripts/fix_flashcard_glosses.py --dry-run
  .venv/Scripts/python scripts/fix_flashcard_glosses.py
"""

from __future__ import annotations

import argparse
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from app.db.models import WordEntryKind
from app.services.content_import import ParsedEntry
from app.services.ecdict import lookup, lookup_for_learner
from app.services.zh_enrich import learner_short_zh, short_zh_from_ecdict, with_inflection_mark

APP_DB = ROOT / "data" / "cici_english.db"


def old_generated_zh(en: str) -> str:
    hit = lookup(en)
    if hit is None:
        return ""
    return short_zh_from_ecdict(hit.meaning)


def new_generated_zh(en: str, kind: str) -> str:
    entry = ParsedEntry(en=en, zh="", kind=WordEntryKind.parse(kind))
    if entry.kind == WordEntryKind.sentence or " " in en.strip():
        return ""
    hit = lookup_for_learner(en)
    if hit is None:
        return ""
    surface = en.strip().lower()
    stemmed = (hit.word or "").strip().lower() not in {"", surface}
    prefer_verb = stemmed and (
        surface.endswith(("ed", "ing"))
        or surface
        in {
            "ate", "had", "went", "was", "were", "came", "saw", "gave", "took",
            "got", "made", "did", "said", "ran", "swam", "flew", "drew", "knew",
            "brought", "caught", "slept", "wore", "drank", "wrote", "rode", "sang",
        }
    )
    prefer_adj = stemmed and surface.endswith(("er", "est", "ier", "iest"))
    zh = learner_short_zh(
        hit.meaning,
        prefer_verb=prefer_verb,
        prefer_adj=prefer_adj and not prefer_verb,
        prefer_aux=surface in {"can", "could", "must", "should"},
    )
    return with_inflection_mark(en, zh, hit.word)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--db", default=str(APP_DB))
    args = parser.parse_args()

    conn = sqlite3.connect(args.db)
    conn.row_factory = sqlite3.Row
    rows = list(
        conn.execute(
            "SELECT e.id, e.en, e.zh, e.kind, t.title AS book, u.title AS unit "
            "FROM word_entries e "
            "JOIN textbook_units u ON u.id = e.unit_id "
            "JOIN textbooks t ON t.id = u.textbook_id "
            "WHERE t.title LIKE '闪卡%'"
        )
    )

    updates: list[tuple[int, str, str, str, str, str]] = []
    for row in rows:
        en = (row["en"] or "").strip()
        old = (row["zh"] or "").strip()
        generated_old = old_generated_zh(en)
        if not generated_old or old != generated_old:
            continue
        new = new_generated_zh(en, row["kind"] or "word")
        if not new or new == old:
            continue
        updates.append((row["id"], en, old, new, row["book"], row["unit"]))

    print(f"flashcard rows={len(rows)} generated_updates={len(updates)}")
    for item in updates:
        print(f"  {item[4]} / {item[5]} | {item[1]} | {item[2]}  =>  {item[3]}")

    hw_updates = 0
    if not args.dry_run:
        for entry_id, en, old, new, _book, _unit in updates:
            conn.execute("UPDATE word_entries SET zh=? WHERE id=?", (new, entry_id))
            cur = conn.execute(
                "UPDATE homework_words SET zh=? WHERE en=? AND zh=?",
                (new, en, old),
            )
            hw_updates += cur.rowcount
        conn.commit()
        print(f"updated word_entries={len(updates)} homework_words={hw_updates}")
    else:
        for _entry_id, en, old, _new, _book, _unit in updates:
            hw_updates += conn.execute(
                "SELECT COUNT(*) FROM homework_words WHERE en=? AND zh=?",
                (en, old),
            ).fetchone()[0]
        print(f"dry-run homework_words would update={hw_updates}")
    conn.close()


if __name__ == "__main__":
    main()
