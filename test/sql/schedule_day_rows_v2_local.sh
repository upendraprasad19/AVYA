#!/usr/bin/env bash
# test/sql/schedule_day_rows_v2_local.sh
#
# Local proof of supabase/migrations/196_schedule_day_rows_v2.sql (OI-538 Landing 4a hermes folds; reviewed as a draft,
# copied byte for byte to the migration and applied 2026-12-02). LOCAL ONLY: it creates and drops databases inside
# ONE docker container whose name must be on the allowlist below, and it never takes a host or URL argument, so it
# cannot reach the live project.
#
#   bash test/sql/schedule_day_rows_v2_local.sh [function-file]   # default: migration 196; pass a copy to try a mutant
#
# Steps: (1) container l4a-pgtest (public.ecr.aws/supabase/postgres:17.6.1.084, 127.0.0.1:54338) is started if absent;
# (2) a replica: public.users(id), the `private` schema, auth.uid(), migration 192 (the two week-row tables) and
# migration 194 (the function as live) applied as is; (3) the v2 file with --single-transaction (its DROP, CREATE,
# grants and self-check; the self-check can abort it); (4) 194's cases file (every case must still pass) and the v2 cases
# file; (5) mutants, each one change to the v2 file on a fresh replica: each must abort the apply or fail a case.
set -eu

CONTAINER=l4a-pgtest
case "$CONTAINER" in l4a-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FN="${1:-$ROOT/supabase/migrations/196_schedule_day_rows_v2.sql}"
V194="$ROOT/supabase/migrations/194_schedule_day_rows.sql"
TABLES="$ROOT/supabase/migrations/192_schedule_week_rows.sql"
CASES="$ROOT/test/sql/schedule_day_rows_local_cases.sql"
CASES_V2="$ROOT/test/sql/schedule_day_rows_v2_local_cases.sql"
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
  psql_db "$1" --single-transaction < "$V194" >/dev/null
}

run_cases() {
  for f in "$CASES" "$CASES_V2"; do
    psql_db "$1" < "$f" > "$WORK/cases.out" 2>&1 || true
    if ! tail -1 "$WORK/cases.out" | grep -qx "ALL CASES PASSED"; then
      echo "$(basename "$f"): $(grep -m1 -E "FAIL|ERROR" "$WORK/cases.out" || tail -1 "$WORK/cases.out")"
      return
    fi
  done
  echo "ALL CASES PASSED"
}

echo "[build] l4a_new = replica (192 + 194) + $(basename "$FN")"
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
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; SURV=1; return 0; fi
  echo "[mutant] $name: KILLED ($R)"
}

mutant W1_no_size_bound     "s/  AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END/  AND jsonb_typeof(w.days) = 'object'/"
mutant W25_no_weeks_bound  "s/  AND CASE WHEN pg_column_size(p.weeks) <= 65536 THEN jsonb_typeof(p.weeks) = 'array' ELSE false END/  AND jsonb_typeof(p.weeks) = 'array'/"
# Seat B F2: the cross-user guard has two legs (the join and the redundant ANY); each mutant drops ONE, so a case can
# only catch the pair together: W27 drops both (any user's row of a listed Monday) and V7 must redden.
mutant W26_join_true        's/    JOIN plans pl ON pl.user_id = w.user_id/    JOIN plans pl ON true/'
mutant W27_cross_user       's/    JOIN plans pl ON pl.user_id = w.user_id/    JOIN plans pl ON true/; s/    WHERE w.user_id = ANY (p_user_ids)/    WHERE true/'
# W28 (drop the plans CTE's `p.user_id = ANY`) is EQUIVALENT and not run: `wk` keeps `w.user_id = ANY (p_user_ids)`
# and joins `pl.user_id = w.user_id`, so a plan row of another user can never match. The CASE order of each size bound
# (the bound before `jsonb_typeof`) changes cost only, never a row: no case can see it, so it is pinned by source
# (test/contracts/schedule_day_rows_migration_test.dart), not by a mutant here.
mutant W2_no_template_col   "s/h.v ->> 'workout_name', h.v ->> 'template_id'/h.v ->> 'workout_name', NULL::text/"
mutant W3_no_own_week       's/    JOIN span s ON s.d >= wk.week_start AND s.d < wk.week_start + 7/    JOIN span s ON true/'
mutant W4_no_object_value   "s/  WHERE jsonb_typeof(h.v) = 'object'/  WHERE h.v IS NOT NULL/"
mutant W5_no_manifest       's/      AND pl.weeks @> jsonb_build_array(to_char(w.week_start, .YYYY-MM-DD.))/      AND true/'
mutant W6_no_week_trunc     "s/date_trunc('week', p_from::timestamp)::date/p_from/"
# W7 (drop `jsonb_typeof(w.days) = 'object'`) is EQUIVALENT here and not run: a direct `->` lookup on a non-object days
# value yields NULL (194 needed the guard because jsonb_each raises on one); the guard stays only to skip the work, and
# case C3 (u4's non-object days reads nothing) holds either way.
mutant W8_no_page_cap       's/  LIMIT least(p_limit, 1000);/  LIMIT p_limit;/'
mutant W9_span_71           's/p_to - p_from > 69/p_to - p_from > 70/'
mutant W10_user_cap_off     's/cardinality(p_user_ids) > 100/cardinality(p_user_ids) > 1000/'
mutant W11_invoker          's/^SECURITY DEFINER$/SECURITY INVOKER/'
mutant W12_anon_kept        '/^REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid\[\], date, date, integer, integer) FROM anon;/d'
mutant W13_authed_kept      '/^REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid\[\], date, date, integer, integer) FROM authenticated;/d'
mutant W14_public_kept      '/^REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid\[\], date, date, integer, integer) FROM PUBLIC;/d'
# W15 (drop the GRANT to service_role) is EQUIVALENT and not run: Supabase's default privileges (mirrored by the replica,
# `ALTER DEFAULT PRIVILEGES ... GRANT ALL ON FUNCTIONS TO ... service_role`) already give service_role EXECUTE on a new
# function; the GRANT is restated so the file does not depend on that default, and the self-check reads the result.
mutant W16_no_search_path   "/^SET search_path = ''$/d"
mutant W17_volatile         's/^STABLE$/VOLATILE/'
mutant W18_no_order_day     's/  ORDER BY h.user_id, h.d, h.week_start/  ORDER BY h.user_id, h.week_start/'
mutant W19_later_week_first 's/  ORDER BY h.user_id, h.d, h.week_start/  ORDER BY h.user_id, h.d, h.week_start DESC/'
mutant W20_lt_to            's/      AND w.week_start <= p_to/      AND w.week_start < p_to/'
mutant W21_null_offset      's/ OR p_offset IS NULL OR / OR /'
mutant W22_day_unpadded     "s/to_char(s.d, 'YYYY-MM-DD')/to_char(s.d, 'YYYY-MM-FMDD')/"
mutant W23_span_short       's/generate_series(p_from::timestamp, p_to::timestamp/generate_series(p_from::timestamp, (p_to - 1)::timestamp/'
mutant W24_no_drop          '/^DROP FUNCTION IF EXISTS public.schedule_day_rows(uuid\[\], date, date, integer, integer);$/d'
if [ "${SURV:-0}" = 1 ]; then echo "FAIL: a mutant survived"; exit 1; fi
echo "PASS: cases green on the function; every mutant killed"
