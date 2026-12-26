#!/usr/bin/env bash
# test/sql/oi530_schedule_week_rows_local.sh
#
# Local proof of migration 192 (OI-530 Landing B; reviewed as test/sql/oi530_schedule_week_rows_draft.sql, copied byte for
# byte to supabase/migrations/192_schedule_week_rows.sql and applied 2026-11-28; the draft is deleted). LOCAL ONLY: it creates
# and drops databases inside ONE docker container whose name must be on the allowlist below, and it never takes a host or
# URL argument, so it cannot reach the live project.
#
#   sh test/sql/oi530_schedule_week_rows_local.sh [migration-file]   # default: migration 192; pass a copy to try a mutant
#
# Steps:
#   1. Container oi530-pgtest (public.ecr.aws/supabase/postgres:17.6.1.084, 127.0.0.1:54337) is started if absent.
#   2. A database from scratch: a replica of what the migration touches (public.users(id), the `private` schema, the live
#      DEFAULT PRIVILEGES that grant every new public table to anon/authenticated/service_role, read live 2026-11-28),
#      then the migration with --single-transaction (its self-check DO block can abort it).
#   3. The cases file (T1-T2 touch trigger, R1-R6 RLS and anon, F1 FK cascade, P1 index).
#   4. Mutants: each is a copy of the migration with ONE change, applied to a fresh replica; each must make the migration
#      abort (self-check) or a case fail.
set -eu

CONTAINER=oi530-pgtest
case "$CONTAINER" in oi530-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG="${1:-$ROOT/supabase/migrations/192_schedule_week_rows.sql}"
CASES="$ROOT/test/sql/oi530_schedule_week_rows_local_cases.sql"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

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

psql_db() { db=$1; shift; docker exec -i "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
CREATE SCHEMA IF NOT EXISTS private;
-- auth.uid() exactly as this image defines it in its own `postgres` database (a new database has no auth schema).
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid; $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
SQL
}

run_cases() {  # run_cases <db>  -> prints the passing summary, else the first failure line
  psql_db "$1" < "$CASES" > "$WORK/cases.out" 2>&1 || true
  if tail -1 "$WORK/cases.out" | grep -qx "ALL CASES PASSED"; then echo "ALL CASES PASSED"
  else grep -m1 -E "FAIL|ERROR" "$WORK/cases.out" || tail -1 "$WORK/cases.out"; fi
}

echo "[build] oi530_new = replica + migration ($(basename "$MIG"))"
replica oi530_new
psql_db oi530_new --single-transaction < "$MIG" >/dev/null
OUT=$(run_cases oi530_new)
echo "[cases] $OUT"
[ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: cases on the migration"; exit 1; }

# Mutants. Each sed must change the file (checked with cmp), or the mutant is invalid.
mutant() {  # mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$MIG" > "$WORK/$name.sql"
  if cmp -s "$MIG" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  replica oi530_mut
  if ! psql_db oi530_mut --single-transaction < "$WORK/$name.sql" > "$WORK/$name.apply" 2>&1; then
    echo "[mutant] $name: KILLED (migration aborted: $(grep -o 'oi530: [^"]*' "$WORK/$name.apply" | head -1))"
    return
  fi
  R=$(run_cases oi530_mut)
  if [ "$R" = "ALL CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; exit 1; fi
  echo "[mutant] $name: KILLED ($R)"
}

mutant M1_no_noop_weeks   '/user_schedule_weeks_touch()/,/END;/{/IF NEW IS NOT DISTINCT FROM OLD THEN/,/END IF;/d}'
mutant M2_no_noop_plan    '/user_workout_plan_touch()/,/END;/{/IF NEW IS NOT DISTINCT FROM OLD THEN/,/END IF;/d}'
mutant M3_no_stamp        '/user_schedule_weeks_touch()/,/END;/{/NEW.updated_at := now();/d}'
mutant M4_select_all      's/FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);/FOR SELECT TO authenticated USING (true);/'
mutant M5_insert_any      '0,/FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);/s//FOR INSERT TO authenticated WITH CHECK (true);/'
mutant M6_no_cascade      '0,/REFERENCES public.users(id) ON DELETE CASCADE,/s//REFERENCES public.users(id),/'
mutant M7_anon_kept       '/^REVOKE ALL ON TABLE public.user_schedule_weeks FROM anon;/d'
mutant M8a_weeks_update_no_check '0,/  WITH CHECK ((SELECT auth.uid()) = user_id);/s//  WITH CHECK (true);/'
mutant M8b_plan_update_no_check  '/user_workout_plan_update_own ON public.user_workout_plan$/,/WITH CHECK/s/  WITH CHECK ((SELECT auth.uid()) = user_id);/  WITH CHECK (true);/'
mutant M9_plan_anon_kept   '/^REVOKE ALL ON TABLE public.user_workout_plan FROM anon;/d'
mutant M10_plan_select_all '/user_workout_plan_select_own ON public.user_workout_plan$/,/USING/s/USING ((SELECT auth.uid()) = user_id);/USING (true);/'
mutant M11_plan_no_cascade 's/user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,/user_id uuid PRIMARY KEY REFERENCES public.users(id),/'
mutant M12_trigger_on_insert 's/BEFORE UPDATE ON public.user_schedule_weeks/BEFORE INSERT OR UPDATE ON public.user_schedule_weeks/'
mutant M13_no_updated_default '0,/updated_at timestamptz NOT NULL DEFAULT now(),/s//updated_at timestamptz NOT NULL,/'
mutant M14_index_reordered 's/ON public.user_schedule_weeks (user_id, updated_at, week_start);/ON public.user_schedule_weeks (user_id, week_start, updated_at);/'
mutant M15_truncate_kept   '/^REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_schedule_weeks FROM authenticated;/d'
mutant M16_trigger_disabled 's/^-- 5. Self-check/ALTER TABLE public.user_workout_plan DISABLE TRIGGER trg_user_workout_plan_touch;\n-- 5. Self-check/'
echo "PASS: cases green on the migration; every mutant killed"
