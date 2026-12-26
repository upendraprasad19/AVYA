#!/usr/bin/env bash
# test/sql/oi530_backfill_local.sh
#
# Local rehearsal of the OI-530 Landing C backfill (docs/plans/oi530-landing-c-flip.md section 2):
# test/sql/oi530_week_rows_backfill.sql and its check test/sql/oi530_week_rows_backfill_check.sql. LOCAL ONLY: it creates
# and drops databases inside ONE docker container whose name must be on the allowlist below, and it never takes a host
# or URL argument, so it cannot reach the live project.
#
#   sh test/sql/oi530_backfill_local.sh [backfill-file]   # default: the committed file; pass a copy to try a mutant
#
# Every case runs on a fresh replica: public.users, a two-column public.user_progress (user_id, plan_json), and
# migration 192 itself. The fixture bundles are test/sql/fixtures/oi530_backfill_bundles.json (the Dart parity test,
# test/sync/oi530_backfill_parity_test.dart, reads the same file); the SQL output must equal
# test/sql/fixtures/oi530_backfill_expected.json.
#   G1  the file applies; its output equals the golden; no week row without a plan row
#   G2  the check query: every c* = 0, counts 7 bundles / 13 entries / 9 week rows / 7 plan rows
#   G3  a second run aborts on the precondition and changes nothing
#   V1  (precondition stripped) an existing week row and an existing plan row stay byte-identical (ON CONFLICT DO NOTHING)
#   V2  (precondition stripped) a plan row of a user with no qualifying bundle: the postcondition aborts, nothing written
#   D1-D12 the check query sees each damage (in BEGIN ... ROLLBACK on the G1 database); every clause of the check has a
#          damage only it sees and a check mutant that removes it (C1-C7; c4's isodow term is redundant with its key
#          term, since a non-Monday row either holds a key of another week or no valid key, so it has no own mutant)
# Then the mutants: each is a copy with ONE change (cmp must differ) and must fail a case.
set -eu

CONTAINER=oi530-pgtest
case "$CONTAINER" in oi530-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FILE="${1:-$ROOT/test/sql/oi530_week_rows_backfill.sql}"
CHECK="$ROOT/test/sql/oi530_week_rows_backfill_check.sql"
MIG="$ROOT/supabase/migrations/192_schedule_week_rows.sql"
BUNDLES="$ROOT/test/sql/fixtures/oi530_backfill_bundles.json"
GOLDEN="$ROOT/test/sql/fixtures/oi530_backfill_expected.json"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
for f in "$FILE" "$CHECK" "$MIG" "$BUNDLES" "$GOLDEN"; do [ -f "$f" ] || { echo "MISSING FILE: $f"; exit 2; }; done

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=oi530local -p 127.0.0.1:54337:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS="-c client_min_messages=warning" "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

# The fixture rows as SQL (a JSON null bundle = a NULL plan_json column).
python3 -I - "$BUNDLES" > "$WORK/seed.sql" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
b.pop('_comment', None)
ids = sorted(b) + ['a0000000-0000-0000-0000-0000000000ff']
print("INSERT INTO public.users (id) VALUES " + ", ".join("('%s')" % i for i in ids) + ";")
for uid in sorted(b):
    v = b[uid]
    lit = "NULL" if v is None else "$j$" + json.dumps(v) + "$j$::jsonb"
    print("INSERT INTO public.user_progress (user_id, plan_json) VALUES ('%s', %s);" % (uid, lit))
PY

replica() {  # replica <db>: users + user_progress + migration 192 + the fixture bundles
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
CREATE SCHEMA IF NOT EXISTS private;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid; $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_progress (user_id uuid PRIMARY KEY REFERENCES public.users(id), plan_json jsonb);
SQL
  psql_db "$1" --single-transaction < "$MIG" >/dev/null
  psql_db "$1" < "$WORK/seed.sql" >/dev/null
}

dump() {  # dump <db>: the plan rows and their week rows as one JSON object, plus orphan week rows
  psql_db "$1" -c "SELECT jsonb_build_object('rows', COALESCE((SELECT jsonb_object_agg(pr.user_id::text,
      jsonb_build_object('plan', pr.plan, 'plan_start_date', pr.plan_start_date, 'plan_end_date', pr.plan_end_date,
        'weeks', pr.weeks, 'days_by_week', COALESCE((SELECT jsonb_object_agg(w.week_start::text, w.days)
          FROM public.user_schedule_weeks w WHERE w.user_id = pr.user_id), '{}'::jsonb)))
      FROM public.user_workout_plan pr), '{}'::jsonb),
    'orphan_weeks', (SELECT count(*) FROM public.user_schedule_weeks w
      WHERE NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = w.user_id)))"
}

matches_golden() {  # matches_golden <dump-file> -> "ok" or the first difference
  python3 -I - "$1" "$GOLDEN" <<'PY'
import json, sys
got = json.load(open(sys.argv[1])); want = json.load(open(sys.argv[2])); want.pop('_comment', None)
if got['orphan_weeks'] != 0: print('orphan week rows: %s' % got['orphan_weeks']); sys.exit()
rows = got['rows']
for uid in sorted(set(rows) | set(want)):
    if rows.get(uid) != want.get(uid):
        print('user %s: got %s want %s' % (uid, json.dumps(rows.get(uid), sort_keys=True), json.dumps(want.get(uid), sort_keys=True))); sys.exit()
print('ok')
PY
}

check_row() { psql_db "$1" < "$CHECK" | tr '|' ' '; }

strip_pre() {  # strip_pre <in> <out>: the file without its precondition DO block (variant cases only)
  awk 'BEGIN{skip=0} /^DO \$pre\$/{skip=1} skip==0{print} skip==1 && /^\$pre\$;/{skip=0}' "$1" > "$2"
}

suite() {  # suite <backfill-file> -> "ALL CASES PASSED" or the first failing case
  f=$1
  replica oi530_bf
  if ! psql_db oi530_bf < "$f" > "$WORK/g1.out" 2>&1; then echo "G1 FAIL: apply aborted: $(grep -m1 -E 'ERROR' "$WORK/g1.out")"; return; fi
  dump oi530_bf > "$WORK/g1.json"
  r=$(matches_golden "$WORK/g1.json"); [ "$r" = ok ] || { echo "G1 FAIL: $r"; return; }
  c=$(check_row oi530_bf); [ "$c" = "0 0 0 0 7 13 9 7" ] || { echo "G2 FAIL: check row [$c]"; return; }
  if psql_db oi530_bf < "$f" > "$WORK/g3.out" 2>&1; then echo "G3 FAIL: a second run did not abort"; return; fi
  grep -q 'is not empty' "$WORK/g3.out" || { echo "G3 FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/g3.out")"; return; }
  dump oi530_bf > "$WORK/g3.json"; cmp -s "$WORK/g1.json" "$WORK/g3.json" || { echo "G3 FAIL: rows changed"; return; }

  for d in D1 D2 D3 D4 D5 D6 D7 D8 D9 D10 D11 D12; do
    case $d in
      D1) dmg="UPDATE public.user_schedule_weeks SET days = jsonb_set(days, '{schedule_2026-11-04,type}', '\"workout\"') WHERE user_id = 'a0000000-0000-0000-0000-000000000001' AND week_start = '2026-11-02';"; col=1 ;;
      D2) dmg="UPDATE public.user_schedule_weeks SET days = days || '{\"schedule_2026-11-05\": {\"x\": 1}}' WHERE user_id = 'a0000000-0000-0000-0000-000000000001' AND week_start = '2026-11-02';"; col=2 ;;
      D3) dmg="UPDATE public.user_workout_plan SET plan_start_date = NULL WHERE user_id = 'a0000000-0000-0000-0000-000000000001';"; col=3 ;;
      D4) dmg="INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES ('a0000000-0000-0000-0000-000000000001', '2026-11-03', '{\"schedule_2026-11-09\": {\"date\": \"2026-11-09\"}}');"; col=4 ;;
      D5) dmg="DELETE FROM public.user_workout_plan WHERE user_id = 'a0000000-0000-0000-0000-000000000006';"; col=3 ;;
      D6) dmg="UPDATE public.user_workout_plan SET plan_end_date = '2026-03-01' WHERE user_id = 'a0000000-0000-0000-0000-000000000002';"; col=3 ;;
      D7) dmg="DELETE FROM public.user_schedule_weeks WHERE user_id = 'a0000000-0000-0000-0000-000000000001' AND week_start = '2026-11-09';"; col=1 ;;
      D8) dmg="INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES ('a0000000-0000-0000-0000-000000000001', '2026-11-16', '{}');"; col=2 ;;
      D9) dmg="INSERT INTO public.user_workout_plan (user_id, plan) VALUES ('a0000000-0000-0000-0000-000000000004', '{\"phase\": 1}');"; col=3 ;;
      D10) dmg="UPDATE public.user_workout_plan SET weeks = '[\"2026-11-02\"]' WHERE user_id = 'a0000000-0000-0000-0000-000000000001';"; col=3 ;;
      D11) dmg="UPDATE public.user_workout_plan SET plan = '{\"phase\": 9}' WHERE user_id = 'a0000000-0000-0000-0000-000000000001';"; col=3 ;;
      D12) dmg="UPDATE public.user_schedule_weeks SET days = days || '{\"schedule_2026-11-09\": {\"date\": \"2026-11-09\", \"type\": \"workout\", \"status\": \"planned\", \"exercises\": [{\"id\": \"e1\", \"sets\": 3}]}}' WHERE user_id = 'a0000000-0000-0000-0000-000000000001' AND week_start = '2026-11-02';"; col=4 ;;
    esac
    { echo "BEGIN;"; echo "$dmg"; cat "$CHECK"; echo "ROLLBACK;"; } > "$WORK/$d.sql"
    v=$(psql_db oi530_bf < "$WORK/$d.sql" | grep -E '^[0-9]+(\|[0-9]+){7}$' | tail -1 | cut -d'|' -f"$col")
    [ "${v:-0}" -gt 0 ] 2>/dev/null || { echo "$d FAIL: check column $col did not see the damage (got [$v])"; return; }
  done
  c=$(check_row oi530_bf); [ "$c" = "0 0 0 0 7 13 9 7" ] || { echo "D FAIL: a damage case was not rolled back [$c]"; return; }

  strip_pre "$f" "$WORK/variant.sql"
  replica oi530_v1
  psql_db oi530_v1 -c "INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
      ('a0000000-0000-0000-0000-000000000001', '2026-11-02', '{\"schedule_2026-11-02\": {\"x\": \"device\"}}');
    INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks) VALUES
      ('a0000000-0000-0000-0000-000000000003', '{\"phase\": 99}', '2026-01-05', NULL, '[\"2026-11-09\"]');" >/dev/null
  if ! psql_db oi530_v1 < "$WORK/variant.sql" > "$WORK/v1.out" 2>&1; then echo "V1 FAIL: variant aborted: $(grep -m1 ERROR "$WORK/v1.out")"; return; fi
  v=$(psql_db oi530_v1 -c "SELECT days::text FROM public.user_schedule_weeks WHERE user_id = 'a0000000-0000-0000-0000-000000000001' AND week_start = '2026-11-02'")
  [ "$v" = '{"schedule_2026-11-02": {"x": "device"}}' ] || { echo "V1 FAIL: the existing week row changed: $v"; return; }
  v=$(psql_db oi530_v1 -c "SELECT plan::text || '|' || plan_start_date || '|' || coalesce(plan_end_date, 'NULL') || '|' || weeks::text FROM public.user_workout_plan WHERE user_id = 'a0000000-0000-0000-0000-000000000003'")
  [ "$v" = '{"phase": 99}|2026-01-05|NULL|["2026-11-09"]' ] || { echo "V1 FAIL: the existing plan row changed: $v"; return; }
  v=$(psql_db oi530_v1 -c "SELECT count(*) FROM public.user_workout_plan")
  [ "$v" = 7 ] || { echo "V1 FAIL: $v plan rows"; return; }

  replica oi530_v2
  psql_db oi530_v2 -c "INSERT INTO public.user_workout_plan (user_id, plan) VALUES ('a0000000-0000-0000-0000-000000000004', '{\"phase\": 1}');" >/dev/null
  if psql_db oi530_v2 < "$WORK/variant.sql" > "$WORK/v2.out" 2>&1; then echo "V2 FAIL: the postcondition did not abort"; return; fi
  grep -q 'plan rows for' "$WORK/v2.out" || { echo "V2 FAIL: aborted for another reason: $(grep -m1 ERROR "$WORK/v2.out")"; return; }
  v=$(psql_db oi530_v2 -c "SELECT (SELECT count(*) FROM public.user_schedule_weeks) || '/' || (SELECT count(*) FROM public.user_workout_plan)")
  [ "$v" = "0/1" ] || { echo "V2 FAIL: rows were written ($v)"; return; }
  echo "ALL CASES PASSED"
}

OUT=$(suite "$FILE")
echo "[cases] $OUT"
[ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: cases on $(basename "$FILE")"; exit 1; }

# Mutants of the backfill. Each sed must change the file (checked with cmp), or the mutant is invalid.
mutant() {  # mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$FILE" > "$WORK/$name.sql"
  if cmp -s "$FILE" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  R=$(suite "$WORK/$name.sql")
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; exit 1; fi
  echo "[mutant] $name: KILLED ($R)"
}
mutant M1_no_date_check_weeks "0,/^  AND pg_input_is_valid(substr(e.key, 10), 'date')$/{//d}"
mutant M2_keep_null_days      "/^  AND e.value <> 'null'::jsonb$/d"
mutant M3_sunday_next_monday  "/^SELECT p.user_id, substr\|^GROUP BY p.user_id/s/isodow/dow/g"
mutant M4_weeks_do_update     "s/ON CONFLICT (user_id, week_start) DO NOTHING;/ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;/"
mutant M5_plan_do_update      "s/ON CONFLICT (user_id) DO NOTHING;/ON CONFLICT (user_id) DO UPDATE SET plan = EXCLUDED.plan;/"
mutant M6_no_precondition     '/^DO \$pre\$/,/^\$pre\$;/d'
mutant M7_no_postcondition    "s/  IF n_plan_rows <> n_bundles THEN/  IF false THEN/"
mutant M8_plan_rows_for_null_plan "/^INSERT INTO public.user_workout_plan/,/^ON CONFLICT (user_id)/{/^  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb$/d}"
mutant M9_manifest_keeps_null "s/^           AND v <> 'null'::jsonb) x), '\[\]'::jsonb)$/           ) x), '[]'::jsonb)/"
mutant M10_start_date_any_json "s/^       CASE WHEN jsonb_typeof(p.plan_json -> 'plan_start_date') = 'string' THEN p.plan_json ->> 'plan_start_date' END,$/       p.plan_json ->> 'plan_start_date',/"

# Mutants of the check query: each must leave a damage case unseen (or break G2).
check_mutant() {  # check_mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$CHECK" > "$WORK/$name.check.sql"
  if cmp -s "$CHECK" "$WORK/$name.check.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  saved=$CHECK; CHECK="$WORK/$name.check.sql"
  R=$(suite "$FILE")
  CHECK=$saved
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; exit 1; fi
  echo "[mutant] $name: KILLED ($R)"
}
check_mutant C1_start_date_neq "s/^        OR pr.plan_start_date IS DISTINCT FROM$/        OR pr.plan_start_date <>/"
check_mutant C2_missing_week_row_unseen "s/WHERE w.user_id IS NULL OR (w.days -> ve.key) IS DISTINCT FROM ve.value/WHERE (w.days -> ve.key) <> ve.value/"
check_mutant C3_no_empty_days_term "/^  + (SELECT count(\*) FROM public.user_schedule_weeks w WHERE w.days = '{}'::jsonb) AS c2_weeks_to_bundle,$/s/.*/  AS c2_weeks_to_bundle,/"
check_mutant C4_no_orphan_plan_term "s/       WHERE NOT EXISTS (SELECT 1 FROM q WHERE q.user_id = pr.user_id)) AS c3_plan_rows,/       WHERE false) AS c3_plan_rows,/"
check_mutant C5_no_plan_clause "/^        OR pr.plan IS DISTINCT FROM q.b -> 'plan'$/d"
check_mutant C6_no_weeks_clause "s/^        OR pr.weeks IS DISTINCT FROM em.weeks)$/        )/"
check_mutant C7_no_other_week_key_term "s/       WHERE wk.d IS NOT NULL AND wk.d - (extract(isodow FROM wk.d)::int - 1) <> wk.week_start) AS c4_week_shape,/       WHERE false) AS c4_week_shape,/"
echo "PASS: cases green on the backfill; every mutant killed"
