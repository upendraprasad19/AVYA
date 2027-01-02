#!/usr/bin/env python3
"""Print the migrations that are newer than supabase/local/live_structure.sql, in the order to apply them (OI-632).

Usage: pick_migrations.py <structure.sql> <migrations dir>
A name this script cannot place stops it: a migration that is quietly not applied would leave the tests green on a
database that lacks it.
"""
import pathlib
import re
import sys

# Applied in March 2026, long before the structure file. No new file may use such a name.
OLD_NAMES = {
    "20260328000001_video_renders.sql",
    "20260330_create_promo_codes.sql",
    "20260331000001_add_pgvector_memory.sql",
    "all_migrations_combined.sql",
}


def pick(structure, names):
    marks = re.findall(r"^-- includes migrations through: (\d+)$", structure, re.M)
    if len(marks) != 1:
        raise SystemExit("the structure file does not say once which migrations it includes")
    mark = (int(marks[0]), "")
    newer, unknown = [], []
    for name in names:
        match = re.fullmatch(r"(\d{3})([a-z]?)_\w+\.sql", name)
        if match:
            key = (int(match[1]), match[2])
            if key > mark:
                newer.append((key, name))
        elif name not in OLD_NAMES:
            unknown.append(name)
    if unknown:
        raise SystemExit(f"cannot place these migrations (want NNN_name.sql): {sorted(unknown)}")
    newer.sort()
    twice = [b[1] for a, b in zip(newer, newer[1:]) if a[0] == b[0]]
    if twice:
        raise SystemExit(f"a number is used twice: {twice}")
    return [name for _, name in newer]


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    folder = pathlib.Path(sys.argv[2])
    for picked in pick(pathlib.Path(sys.argv[1]).read_text("utf-8"), [f.name for f in folder.glob("*.sql")]):
        print(folder / picked)
