#!/usr/bin/env python3
"""Build the database from supabase/migrations/ on a LOCAL throwaway Postgres.

OI-632. Runs every top-level migration once, in the order the ledger says it was
applied, each in its own transaction. A file that fails is tried again after the
others, so the report separates "wrong order" from "cannot run from zero".

Usage: replay_migrations.py <db-url> [--report FILE]
Exit 0 = every file ran in the first pass. 1 = at least one did not. 2 = usage.
Refuses any host that is not this machine.
"""
import json
import pathlib
import subprocess
import sys
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[2]
MIGRATIONS = ROOT / "supabase" / "migrations"
SKIP = {"all_migrations_combined.sql"}


def ordered_files():
    ledger = json.loads((ROOT / "backups" / "applied_migrations.json").read_text("utf-8"))
    applied = {}
    for i, entry in enumerate(ledger):
        applied.setdefault(str(entry["migration"]), (entry["applied_at"][:10], i))
    files = [f for f in sorted(MIGRATIONS.glob("*.sql")) if f.name not in SKIP]
    return sorted(files, key=lambda f: applied.get(f.name.split("_")[0], ("9999", 0))[0]
                  + "|" + f.name)


def run(url, path):
    result = subprocess.run(
        ["psql", url, "-X", "-q", "-v", "ON_ERROR_STOP=1", "--single-transaction", "-f", str(path)],
        capture_output=True, text=True, encoding="utf-8")
    if result.returncode == 0:
        return None
    lines = [l for l in result.stderr.splitlines() if "NOTICE" not in l]
    first = next((i for i, l in enumerate(lines) if "ERROR" in l or "FATAL" in l), 0)
    return " / ".join(l.split(path.name + ":")[-1] for l in lines[first:first + 4])[:500]


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    url = sys.argv[1]
    host = urllib.parse.urlparse(url).hostname
    if host not in ("127.0.0.1", "localhost", "::1"):
        print(f"REFUSED: {host} is not this machine")
        return 2
    files = ordered_files()
    print(f"{len(files)} migrations")
    failed = {}
    for f in files:
        error = run(url, f)
        if error:
            failed[f] = error
            print(f"FAIL  {f.name}: {error}")
    first_pass = dict(failed)
    while failed:
        still = {f: e for f in failed if (e := run(url, f))}
        if len(still) == len(failed):
            break
        failed = still
    print(f"\nfirst pass: {len(files) - len(first_pass)} ran, {len(first_pass)} failed")
    for f in first_pass:
        if f not in failed:
            print(f"ORDER {f.name}: runs later")
    for f, error in failed.items():
        print(f"NEVER {f.name}: {error}")
    return 1 if first_pass else 0


if __name__ == "__main__":
    sys.exit(main())
