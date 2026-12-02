#!/usr/bin/env bash
# test/sql/schedule_day_bounds_local.sh
#
# Local proof of the draft test/sql/schedule_day_bounds_draft.sql (OI-538 Landing 4c; to be copied byte for byte to
# supabase/migrations/195_schedule_day_bounds.sql). LOCAL ONLY: it creates and drops databases inside ONE docker container
# whose name must be on the allowlist below, and it never takes a host or URL argument, so it cannot reach the live
# project.
#
#   sh test/sql/schedule_day_bounds_local.sh [function-file]   # default: the draft; pass a copy to try a mutant
#
# Steps: (1) container l4c-pgtest (public.ecr.aws/supabase/postgres:17.6.1.084, 127.0.0.1:54339) is started if absent;
# (2) a replica: public.users(id), the `private` schema, auth.uid(), and migration 192 (the two week-row tables) applied
# as is; (3) the function file with --single-transaction (its self-check DO block can abort it); (4) the cases file;
# (5) mutants, each one change to the function file on a fresh replica: each must abort the apply or fail a case.
set -eu

CONTAINER=l4c-pgtest
case "$CONTAINER" in l4c-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FN="${1:-$ROOT/test/sql/schedule_day_bounds_draft.sql}"
TABLES="$ROOT/supabase/migrations/192_schedule_week_rows.sql"
CASES="$ROOT/test/sql/schedule_day_bounds_local_cases.sql"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=l4clocal -p 127.0.0.1:54339:5432 \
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

echo "[build] l4c_new = replica + $(basename "$FN")"
replica l4c_new
psql_db l4c_new --single-transaction < "$FN" >/dev/null
OUT=$(run_cases l4c_new)
echo "[cases] $OUT"
[ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: cases on the function"; exit 1; }

SURV=0
mutant() {  # mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$FN" > "$WORK/$name.sql"
  if cmp -s "$FN" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  replica l4c_mut
  if ! psql_db l4c_mut --single-transaction < "$WORK/$name.sql" > "$WORK/$name.apply" 2>&1; then
    echo "[mutant] $name: KILLED (apply aborted: $(grep -o 'schedule_day_bounds: [^"]*' "$WORK/$name.apply" | head -1))"
    return
  fi
  R=$(run_cases l4c_mut)
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; SURV=1; return 0; fi
  echo "[mutant] $name: KILLED ($R)"
}

mutant B1_no_week_bound      's/    WHERE CASE WHEN wk.too_big THEN false/    WHERE CASE WHEN false THEN false/'
mutant B2_week_never_big     's/    SELECT w.user_id, w.week_start, w.days, pg_column_size(w.days) > 262144 AS too_big/    SELECT w.user_id, w.week_start, w.days, false AS too_big/'
mutant B3_no_manifest_bound  "s/      AND CASE WHEN pg_column_size(p.weeks) <= 65536 THEN jsonb_typeof(p.weeks) = 'array' ELSE false END/      AND jsonb_typeof(p.weeks) = 'array'/"
mutant B4_manifest_unreported 's/    SELECT p.user_id, pg_column_size(p.weeks) > 65536 AS too_big/    SELECT p.user_id, false AS too_big/'
mutant B5_join_true          's/    JOIN plans pl ON pl.user_id = w.user_id/    JOIN plans pl ON true/'
mutant B6_cross_user         's/    JOIN plans pl ON pl.user_id = w.user_id/    JOIN plans pl ON true/; s/    WHERE w.user_id = ANY (p_user_ids)/    WHERE true/'
mutant B7_past_own_week      's/    CROSS JOIN generate_series(0, 6) AS g(i)/    CROSS JOIN generate_series(0, 13) AS g(i)/'
mutant B8_no_object_day      "s/                    AND jsonb_typeof(wk.days -> ('schedule_' || to_char(wk.week_start + g.i, 'YYYY-MM-DD'))) = 'object'/                    AND (wk.days -> ('schedule_' || to_char(wk.week_start + g.i, 'YYYY-MM-DD'))) IS NOT NULL/"
mutant B10_min_is_max        's/    SELECT h.user_id, min(h.d) AS f, max(h.d) AS l/    SELECT h.user_id, max(h.d) AS f, max(h.d) AS l/'
mutant B11_no_manifest       's/      AND pl.weeks @> jsonb_build_array(to_char(w.week_start, .YYYY-MM-DD.))/      AND true/'
mutant B12_null_skip_count   's/  SELECT o.user_id, s.f, s.l, coalesce(k.n, 0), o.too_big/  SELECT o.user_id, s.f, s.l, k.n, o.too_big/'
mutant B13_count_every_week  's/    WHERE wk.too_big$/    WHERE true/'
mutant B14_owners_any_user   's/  FROM owners o$/  FROM (SELECT p.user_id, false AS too_big FROM public.user_workout_plan p) o/'
mutant B15_user_cap_off      's/cardinality(p_user_ids) > 100/cardinality(p_user_ids) > 1000/'
mutant B16_invoker           's/^SECURITY DEFINER$/SECURITY INVOKER/'
mutant B17_anon_kept         '/^REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid\[\]) FROM anon;/d'
mutant B18_authed_kept       '/^REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid\[\]) FROM authenticated;/d'
mutant B19_public_kept       '/^REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid\[\]) FROM PUBLIC;/d'
mutant B20_no_search_path    "/^SET search_path = ''$/d"
mutant B21_volatile          's/^STABLE$/VOLATILE/'
mutant B22_null_arg          's/  IF p_user_ids IS NULL THEN/  IF false THEN/'
# Equivalent, not run (each stated): B9 (drop `jsonb_typeof(wk.days) = 'object'`): a `->` lookup on a non-object
# days value yields NULL, so u4 reads nothing either way; the guard only skips the work. The plans CTE's
# `p.user_id = ANY` alone: `wk` keeps its own ANY and the join on user_id, so another user's plan row never matches
# (as migration 196's W28). Dropping the GRANT to service_role: the replica's default privileges (as Supabase's) grant
# it; the self-check reads the result. The CASE order of each size bound changes cost only, never a row: pinned by
# source (test/contracts/schedule_day_bounds_migration_test.dart).
[ "$SURV" = 0 ] || { echo "FAIL: a mutant survived"; exit 1; }
echo "PASS: cases green on the function; every mutant killed"
