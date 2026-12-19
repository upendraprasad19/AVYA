#!/bin/sh
# Local proof of supabase/migrations/198_exercise_library_types_cues_backfill.sql (OI-538 Landing 4d-ii, diagnose
# 7b3e9d). LOCAL ONLY: it creates and drops databases inside ONE docker container and never connects to the live
# project.
#
#   sh test/sql/exercise_library_types_backfill_local.sh [migration-file]   # default: migration 198, else its draft
#
# Steps: (1) container l4d-pgtest (the one the 4d-i rehearsal uses) is started if absent; (2) a replica
# exercise_library: the 872 rows migration 191 seeded (ids read from that file, active) plus 64 inactive rows, with the
# live column types of the columns the migration touches; (3) the migration with --single-transaction, twice (it must be
# idempotent); (4) value checks against the asset; (5) mutants, each on a fresh replica: each must abort the apply.
set -eu

CONTAINER=l4d-pgtest
case "$CONTAINER" in l4d-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
# The migration once applied, else its reviewed draft.
MIG="$ROOT/supabase/migrations/198_exercise_library_types_cues_backfill.sql"
DRAFT="$ROOT/test/sql/exercise_library_types_cues_backfill_draft.sql"
if [ -f "$MIG" ]; then DEFAULT="$MIG"; else DEFAULT="$DRAFT"; fi
FN="${1:-$DEFAULT}"
SEED="$ROOT/supabase/migrations/191_reseed_exercise_library.sql"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=l4dlocal -p 127.0.0.1:54340:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

# The seed's ids: every "('<uuid>'," tuple start in migration 191 (872, checked below).
grep -oE "^\('[0-9a-f-]{36}'," "$SEED" | sed -E "s/^\('([0-9a-f-]{36})',/\1/" | sort -u > "$WORK/ids.txt"
[ "$(wc -l < "$WORK/ids.txt")" -eq 872 ] || { echo "FAIL: expected 872 seed ids in $SEED, got $(wc -l < "$WORK/ids.txt")"; exit 1; }

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
CREATE TABLE public.exercise_library (id uuid PRIMARY KEY, name text, name_aliases text[], exercise_type text,
  is_active boolean NOT NULL DEFAULT true);
CREATE TEMP TABLE _ids (id uuid);
SQL
  { echo "INSERT INTO public.exercise_library (id, name, is_active) VALUES"
    awk 'NR>1{print ","} {printf "(%c%s%c, %cseed %d%c, true)", 39, $0, 39, 39, NR, 39}' "$WORK/ids.txt"
    echo ";"
    echo "INSERT INTO public.exercise_library (id, name, is_active) SELECT gen_random_uuid(), 'retired ' || g, false FROM generate_series(1, 64) g;"
  } | psql_db "$1" >/dev/null
}

apply() {  # apply <db> <file>: exit status of a single-transaction apply
  docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At \
    -v ON_ERROR_STOP=1 --single-transaction -d "$1" < "$2" > "$WORK/apply.log" 2>&1
}

# ---- the migration: applied twice, then its values against the asset ----
replica lib198
apply lib198 "$FN" || { echo "FAIL: first apply"; cat "$WORK/apply.log"; exit 1; }
apply lib198 "$FN" || { echo "FAIL: second apply (not idempotent)"; cat "$WORK/apply.log"; exit 1; }
psql_db lib198 -c "COPY (SELECT id, array_to_json(exercise_types), breathing_cue, warmup_protocol FROM public.exercise_library WHERE exercise_types IS NOT NULL ORDER BY id) TO STDOUT WITH (FORMAT csv)" > "$WORK/got.csv"
python3 -I - "$ROOT/assets/data/exercise_library.json" "$WORK/got.csv" <<'PY'
import csv, hashlib, json, sys
NS = "5a1f0b0c-9dad-11d1-80b4-00c04fd430c8"
def v5(name):
    h = bytearray(hashlib.sha1(bytes.fromhex(NS.replace("-", "")) + name.encode()).digest())
    h[6] = (h[6] & 0x0F) | 0x50; h[8] = (h[8] & 0x3F) | 0x80
    x = h.hex()[:32]
    return f"{x[0:8]}-{x[8:12]}-{x[12:16]}-{x[16:20]}-{x[20:32]}"
def t(v):
    return v if isinstance(v, str) and v.strip() else None
want = {v5("exercise_library|" + x["id"]): (x["exercise_type"], t(x.get("breathing_cue")), t(x.get("warmup_protocol")))
        for x in json.load(open(sys.argv[1], encoding="utf-8"))}
got = {}
for row in csv.reader(open(sys.argv[2], encoding="utf-8")):
    got[row[0]] = (json.loads(row[1]), row[2] if row[2] != "" else None, row[3] if row[3] != "" else None)
bad = [k for k in want if got.get(k) != want[k]] + [k for k in got if k not in want]
if bad or len(got) != len(want):
    print(f"FAIL: {len(bad)} rows differ from the asset (got {len(got)}, want {len(want)}); first: {bad[:3]}")
    sys.exit(1)
print(f"[values] {len(got)} rows equal the asset (types, breathing_cue, warmup_protocol)")
PY
echo "[apply] green twice (idempotent); the self-check passed"

# ---- mutants: each must abort the apply ----
FAILS=0
mutant() {  # mutant <name> <sed-expr>   (a change to a copy of the migration file)
  cp "$FN" "$WORK/m.sql"
  sed -i -E "$2" "$WORK/m.sql"
  if cmp -s "$FN" "$WORK/m.sql"; then echo "[mutant] $1: NOT APPLIED"; FAILS=$((FAILS + 1)); return; fi
  replica lib198_m
  if apply lib198_m "$WORK/m.sql"; then echo "[mutant] $1: SURVIVED"; FAILS=$((FAILS + 1))
  else echo "[mutant] $1: KILLED ($(grep -o 'ERROR: .*' "$WORK/apply.log" | head -1))"; fi
}
mutant M1_wrong_id      "s/(WHERE id = ')[0-9a-f]{8}(-[0-9a-f-]{27}'; -- E001)$/\1ffffffff\2/"
mutant M2_row_dropped   "/; -- E002$/d"
mutant M3_empty_warmup  "0,/warmup_protocol = NULL/s//warmup_protocol = ''/"
mutant M4_compound_lost "/; -- E[0-9]+$/{/ARRAY\['[a-z_]+','compound'/{s/,'compound'//;}}"
mutant M5_no_cue        "0,/breathing_cue = '[^']*'/s//breathing_cue = NULL/"
# M6: a fixture mutant: an asset row that is inactive must abort the apply (the self-check's is_active leg).
replica lib198_m
psql_db lib198_m -c "UPDATE public.exercise_library SET is_active = false WHERE id = (SELECT id FROM public.exercise_library WHERE is_active ORDER BY id LIMIT 1)" >/dev/null
if apply lib198_m "$FN"; then echo "[mutant] M6_inactive_row: SURVIVED"; FAILS=$((FAILS + 1))
else echo "[mutant] M6_inactive_row: KILLED ($(grep -o 'ERROR: .*' "$WORK/apply.log" | head -1))"; fi

psql_db postgres -c "drop database if exists lib198_m" >/dev/null
psql_db postgres -c "drop database if exists lib198" >/dev/null
[ "$FAILS" -eq 0 ] || { echo "FAIL: $FAILS mutant(s) not killed"; exit 1; }
echo "PASS: the migration applies twice and equals the asset; every mutant killed"
