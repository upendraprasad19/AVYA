#!/usr/bin/env bash
# test/sql/schedule_day_rows_local.sh
#
# Local proof of supabase/migrations/194_schedule_day_rows.sql (OI-538 Landing 4a; reviewed as a draft, applied live
# 2026-12-01; the re-created function of hermes folds H-2a / H-3 is proven by test/sql/schedule_day_rows_v2_local.sh). LOCAL ONLY: it creates and drops databases inside ONE docker container
# whose name must be on the allowlist below, and it never takes a host or URL argument, so it cannot reach the live
# project.
#
#   sh test/sql/schedule_day_rows_local.sh [function-file]   # default: migration 194; pass a copy to try a mutant
#
# Steps: (1) container l4a-pgtest (public.ecr.aws/supabase/postgres:17.6.1.084, 127.0.0.1:54338) is started if absent;
# (2) a replica: public.users(id), the `private` schema, auth.uid(), and migration 192 (the two week-row tables) applied
# as is; (3) the function file with --single-transaction (its self-check DO block can abort it); (4) the cases file;
# (5) mutants, each one change to the function file on a fresh replica: each must abort the apply or fail a case.
set -eu

CONTAINER=l4a-pgtest
case "$CONTAINER" in l4a-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FN="${1:-$ROOT/supabase/migrations/194_schedule_day_rows.sql}"
TABLES="$ROOT/supabase/migrations/192_schedule_week_rows.sql"
CASES="$ROOT/test/sql/schedule_day_rows_local_cases.sql"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=l4alocal -p 127.0.0.1:54338:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

replica() {  # replica <db>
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
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
SQL
  psql_db "$1" --single-transaction < "$TABLES" >/dev/null
}

run_cases() {
  psql_db "$1" < "$CASES" > "$WORK/cases.out" 2>&1 || true
  if tail -1 "$WORK/cases.out" | grep -qx "ALL CASES PASSED"; then echo "ALL CASES PASSED"
  else grep -m1 -E "FAIL|ERROR" "$WORK/cases.out" || tail -1 "$WORK/cases.out"; fi
}

echo "[build] l4a_new = replica + $(basename "$FN")"
replica l4a_new
psql_db l4a_new --single-transaction < "$FN" >/dev/null
OUT=$(run_cases l4a_new)
echo "[cases] $OUT"
[ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: cases on the function"; exit 1; }

mutant() {  # mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$FN" > "$WORK/$name.sql"
  if cmp -s "$FN" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  replica l4a_mut
  if ! psql_db l4a_mut --single-transaction < "$WORK/$name.sql" > "$WORK/$name.apply" 2>&1; then
    echo "[mutant] $name: KILLED (apply aborted: $(grep -o 'schedule_day_rows: [^"]*' "$WORK/$name.apply" | head -1))"
    return
  fi
  R=$(run_cases l4a_mut)
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; exit 1; fi
  echo "[mutant] $name: KILLED ($R)"
}

mutant M1_no_manifest      's/      AND pl.weeks @> jsonb_build_array(to_char(w.week_start, .YYYY-MM-DD.))/      AND true/'
mutant M2_no_own_week      's/    AND va.dt >= va.week_start AND va.dt < va.week_start + 7/    AND true/'
mutant M3_no_week_trunc    "s/date_trunc('week', p_from::timestamp)::date/p_from/"
mutant M4_no_object_value  "s/      AND jsonb_typeof(e.value) = 'object'/      AND true/"
mutant M5_no_object_days   "s/      AND jsonb_typeof(w.days) = 'object'/      AND true/"
mutant M6_feb_31           's/        ELSE 28/        ELSE 31/'
mutant M7_no_month_check   's/kv.m BETWEEN 1 AND 12/kv.m >= 1/'
mutant M8_no_page_cap      's/  LIMIT least(p_limit, 1000);/  LIMIT p_limit;/'
mutant M9_span_71          's/p_to - p_from > 69/p_to - p_from > 70/'
mutant M10_user_cap_off    's/cardinality(p_user_ids) > 100/cardinality(p_user_ids) > 1000/'
mutant M11_invoker         's/^SECURITY DEFINER$/SECURITY INVOKER/'
mutant M12_anon_kept       '/^REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid\[\], date, date, integer, integer) FROM anon;/d'
mutant M13_no_order_day    's/  ORDER BY va.user_id, va.dt/  ORDER BY va.user_id/'
mutant M14_from_bound      's/  WHERE va.dt >= p_from AND va.dt <= p_to/  WHERE va.dt <= p_to/'
mutant M15_leap_400        's/ OR kv.y % 400 = 0 THEN 29/ THEN 29/'
mutant M16_leap_century    's/kv.y % 4 = 0 AND kv.y % 100 <> 0/kv.y % 4 = 0/'
mutant M17_no_regex        "s/    WHERE e.key ~ /    WHERE e.key LIKE 'schedule_%' OR e.key ~ /"
mutant M18_lt_to            's/      AND w.week_start <= p_to/      AND w.week_start < p_to/'
mutant M19_day_zero         's/kv.d >= 1/kv.d >= 0/'
mutant M20_no_null_offset   's/ OR p_offset IS NULL OR / OR /'
mutant M21_later_week_first 's/  ORDER BY va.user_id, va.dt, va.week_start/  ORDER BY va.user_id, va.dt, va.week_start DESC/'
echo "PASS: cases green on the function; every mutant killed"
