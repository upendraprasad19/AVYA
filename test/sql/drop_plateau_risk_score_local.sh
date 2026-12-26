#!/usr/bin/env bash
# test/sql/drop_plateau_risk_score_local.sh
#
# Local proof of the OI-606 migration (plan docs/plans/oi606-drop-plateau-risk-score.md): drop
# coach_memory.plateau_risk_score and the third output column of compute_coach_signals_for_user. LOCAL ONLY: one
# docker container on the allowlist below; no host or URL argument, so it cannot reach the live project.
#
#   F=<file> bash test/sql/drop_plateau_risk_score_local.sh   # default: the applied supabase/migrations/215_drop_plateau_risk_score.sql (reviewed as a draft)
#
# The replica is the live state: Supabase's default privileges (EXECUTE on new public functions to anon,
# authenticated, service_role), the tables the function reads, coach_memory with the column and its named CHECK, the
# pre-197 body, then migration 197 itself (so the function is 197's, md5 5a4599c6..., checked). The file under test is
# sent as ONE simple-query string (psql -c), as MCP apply_migration sends it.
# Cases: S0 the replica equals live; A1 column and CHECK gone; A2 shape, definer, path, exact ACL; A3 every fixture
# user's dropout and upgrade equal 197's function's (a renamed copy, called in the SAME statement: one now()); A4
# coach_memory rows and other columns untouched; A5 a new public function DOES get anon EXECUTE here (so the REVOKE is
# needed); G1 a row holding a value aborts the whole file; G2 a changed live body aborts it; R1 the inline rollback
# restores the column, the CHECK and the three-column function (md5, ACL, definer, path as at the start).
# Then mutants of the file, each must be KILLED.
set -eu

CONTAINER=oi606-pgtest
case "$CONTAINER" in oi606-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
F="${F:-$ROOT/supabase/migrations/215_drop_plateau_risk_score.sql}"
OLD="$ROOT/test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql"
M197="$ROOT/supabase/migrations/197_coach_signals_no_plateau.sql"
CASES197="$ROOT/test/sql/coach_signals_no_plateau_local_cases.sql"
LIVE_MD5=5a4599c625fbd8d7d7be6354d38404af
LIVE_ACL='{postgres=X/postgres,service_role=X/postgres}'
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=oi606local -p 127.0.0.1:54341:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }
# The file as ONE simple-query string (an implicit transaction), as apply_migration sends it.
apply_one() { db=$1; file=$2; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" -c "$(cat "$file")"; }

# The fixture users of 197's cases (users, workouts, weigh-ins, sleep, messages, subscriptions, streaks): the lines
# between its t_today temp table and its comparison table.
sed -n '/^CREATE TEMP TABLE t_today/,/^CREATE TEMP TABLE t_cmp/p' "$CASES197" | sed '$d' > "$WORK/seed.sql"
grep -q "INSERT INTO public.users" "$WORK/seed.sql" || { echo "FAIL: the seed was not extracted"; exit 1; }

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.workout_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL);
CREATE TABLE public.ai_coach_interactions (id bigserial PRIMARY KEY, user_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.weight_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, weight_kg numeric);
CREATE TABLE public.sleep_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, duration_hrs numeric);
CREATE TABLE public.user_profile (user_id uuid PRIMARY KEY, daily_calories int);
CREATE TABLE public.nutrition_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, total_calories numeric);
CREATE TABLE public.subscriptions (id bigserial PRIMARY KEY, user_id uuid NOT NULL, status text, end_date timestamptz);
CREATE TABLE public.user_progress (user_id uuid PRIMARY KEY, current_streak_weeks int);
CREATE TABLE public.coach_memory (user_id uuid PRIMARY KEY, dropout_risk_score real,
  plateau_risk_score real CONSTRAINT coach_memory_plateau_risk_score_check CHECK (plateau_risk_score >= 0 AND plateau_risk_score <= 1),
  pro_upgrade_probability real, signals_computed_at timestamptz, coach_notes text,
  updated_at timestamptz NOT NULL DEFAULT now());
CREATE FUNCTION public.coach_memory_touch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at := now(); RETURN NEW; END $$;
CREATE TRIGGER trg_coach_memory_touch BEFORE UPDATE ON public.coach_memory FOR EACH ROW EXECUTE FUNCTION public.coach_memory_touch();
INSERT INTO public.coach_memory (user_id, dropout_risk_score, plateau_risk_score, pro_upgrade_probability,
  signals_computed_at, coach_notes, updated_at) VALUES
  ('00000000-0000-0000-0000-0000000000c1', 0.42, NULL, 0.33, '2026-01-02 00:00:00+00', 'n1', '2026-01-01 00:00:00+00'),
  ('00000000-0000-0000-0000-0000000000c2', 0.10, NULL, 0.66, '2026-01-02 00:00:00+00', 'n2', '2026-01-01 00:00:00+00'),
  ('00000000-0000-0000-0000-0000000000c3', 0.20, NULL, 1.0, '2026-01-02 00:00:00+00', 'n3', '2026-01-01 00:00:00+00');
SQL
  psql_db "$1" --single-transaction < "$OLD" >/dev/null
  psql_db "$1" --single-transaction < "$M197" >/dev/null
  # Persist the fixture (the seed's temp table is recreated per session where needed).
  { cat "$WORK/seed.sql"; } | psql_db "$1" --single-transaction >/dev/null
  # 197's function under another name: the comparison calls old and new in ONE statement (one now()).
  sed -n '29,152p' "$M197" | sed 's/public\.compute_coach_signals_for_user(/public.zz_old_signals(/' > "$WORK/old197.sql"
  grep -q 'public.zz_old_signals(' "$WORK/old197.sql" || { echo "FAIL: 197 copy not renamed"; exit 1; }
  psql_db "$1" --single-transaction < "$WORK/old197.sql" >/dev/null
  psql_db "$1" -c "CREATE TABLE public.zz_snapshot AS SELECT user_id, dropout_risk_score, pro_upgrade_probability, signals_computed_at, coach_notes, updated_at FROM public.coach_memory" >/dev/null
}

state_line() {  # md5|acl|prosecdef|proconfig|result of the live-shaped function
  psql_db "$1" -c "SELECT md5(prosrc)||'|'||proacl::text||'|'||prosecdef::text||'|'||proconfig::text||'|'||pg_get_function_result(oid) FROM pg_proc WHERE oid = 'public.compute_coach_signals_for_user(uuid)'::regprocedure"
}

run_cases() {  # run_cases <db>: after the file applied
  psql_db "$1" > "$WORK/cases.out" 2>&1 <<SQL || true
DO \$c\$
DECLARE r record; n int;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='coach_memory' AND column_name='plateau_risk_score') THEN
    RAISE EXCEPTION 'FAIL A1: the column is still there'; END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname='coach_memory_plateau_risk_score_check') THEN RAISE EXCEPTION 'FAIL A1: the CHECK is still there'; END IF;
  IF pg_get_function_result('public.compute_coach_signals_for_user(uuid)'::regprocedure) <> 'TABLE(dropout_risk_score real, pro_upgrade_probability real)' THEN
    RAISE EXCEPTION 'FAIL A2: result %', pg_get_function_result('public.compute_coach_signals_for_user(uuid)'::regprocedure); END IF;
  IF (SELECT proacl::text FROM pg_proc WHERE oid='public.compute_coach_signals_for_user(uuid)'::regprocedure) <> '$LIVE_ACL' THEN RAISE EXCEPTION 'FAIL A2: ACL'; END IF;
  IF has_function_privilege('anon','public.compute_coach_signals_for_user(uuid)','EXECUTE') OR has_function_privilege('authenticated','public.compute_coach_signals_for_user(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL A2: anon or authenticated can execute'; END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid='public.compute_coach_signals_for_user(uuid)'::regprocedure) THEN RAISE EXCEPTION 'FAIL A2: not definer'; END IF;
  IF (SELECT proconfig FROM pg_proc WHERE oid='public.compute_coach_signals_for_user(uuid)'::regprocedure) IS DISTINCT FROM ARRAY['search_path=public'] THEN RAISE EXCEPTION 'FAIL A2: path'; END IF;
  SELECT count(*) INTO n FROM public.users;
  IF n < 20 THEN RAISE EXCEPTION 'FAIL A3: only % fixture users', n; END IF;
  -- Old (197, renamed) and new in ONE statement: one now(), so the time-based terms are equal.
  FOR r IN SELECT u.id, o.dropout_risk_score AS b_d, o.pro_upgrade_probability AS b_u, a.dropout_risk_score AS a_d, a.pro_upgrade_probability AS a_u
           FROM (SELECT id FROM public.users UNION ALL SELECT '00000000-0000-0000-0000-000000000000'::uuid) u
           CROSS JOIN LATERAL public.zz_old_signals(u.id) o
           CROSS JOIN LATERAL public.compute_coach_signals_for_user(u.id) a LOOP
    IF r.a_d IS DISTINCT FROM r.b_d OR r.a_u IS DISTINCT FROM r.b_u THEN
      RAISE EXCEPTION 'FAIL A3: % changed (dropout % -> %, upgrade % -> %)', r.id, r.b_d, r.a_d, r.b_u, r.a_u; END IF;
  END LOOP;
  IF (SELECT count(*) FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-000000000000')) <> 1 THEN RAISE EXCEPTION 'FAIL A3: missing user rows'; END IF;
  IF (SELECT count(DISTINCT o.dropout_risk_score) FROM public.users u CROSS JOIN LATERAL public.zz_old_signals(u.id) o) < 3
     OR (SELECT count(DISTINCT o.pro_upgrade_probability) FROM public.users u CROSS JOIN LATERAL public.zz_old_signals(u.id) o) < 3 THEN
    RAISE EXCEPTION 'FAIL A3: the fixture does not vary the scores'; END IF;
  IF EXISTS (SELECT user_id, dropout_risk_score, pro_upgrade_probability, signals_computed_at, coach_notes, updated_at FROM public.coach_memory
             EXCEPT SELECT * FROM public.zz_snapshot) OR (SELECT count(*) FROM public.coach_memory) <> 3 THEN
    RAISE EXCEPTION 'FAIL A4: coach_memory rows changed'; END IF;
END \$c\$;
-- A5: a new public function here gets anon EXECUTE by default (so the REVOKE in the file is what removes it).
CREATE FUNCTION public.zz_probe() RETURNS int LANGUAGE sql AS 'SELECT 1';
DO \$p\$ BEGIN
  IF NOT has_function_privilege('anon','public.zz_probe()','EXECUTE') THEN RAISE EXCEPTION 'FAIL A5: the replica default privileges do not grant anon'; END IF;
END \$p\$;
DROP FUNCTION public.zz_probe();
SELECT 'ALL CASES PASSED';
SQL
  if tail -1 "$WORK/cases.out" | grep -qx "ALL CASES PASSED"; then echo "ALL CASES PASSED"
  else grep -m1 -oE "FAIL [^\"]*|ERROR:.*" "$WORK/cases.out" || tail -1 "$WORK/cases.out"; fi
}

main_scenario() {  # main_scenario <db> <file>: "ALL CASES PASSED", or why not
  replica "$1"
  S=$(state_line "$1")
  case "$S" in "$LIVE_MD5|$LIVE_ACL|true|{search_path=public}|TABLE(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real)") ;;
    *) echo "S0 replica is not live-shaped: $S"; return ;; esac
  if ! apply_one "$1" "$2" > "$WORK/apply.out" 2>&1; then echo "APPLY ABORTED: $(grep -m1 -oE 'ERROR:.*' "$WORK/apply.out")"; return; fi
  run_cases "$1"
}

guard_scenario() {  # guard_scenario <db> <file> <setup-sql>: "ABORTED, NOTHING CHANGED" when the file refuses
  replica "$1"
  psql_db "$1" -c "$3" >/dev/null
  if apply_one "$1" "$2" > "$WORK/guard.out" 2>&1; then echo "APPLIED (guard did not stop it)"; return; fi
  C=$(psql_db "$1" -c "SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='coach_memory' AND column_name='plateau_risk_score'")
  R=$(psql_db "$1" -c "SELECT pg_get_function_result('public.compute_coach_signals_for_user(uuid)'::regprocedure)")
  if [ "$C" = 1 ] && [ "$R" = "TABLE(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real)" ]; then
    echo "ABORTED, NOTHING CHANGED"; else echo "ABORTED BUT CHANGED (col $C, result $R)"; fi
}

G1_SETUP="UPDATE public.coach_memory SET plateau_risk_score = 0.5 WHERE user_id = '00000000-0000-0000-0000-0000000000c1'"
G2_SETUP="CREATE OR REPLACE FUNCTION public.compute_coach_signals_for_user(p_user_id uuid) RETURNS TABLE(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real) LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS \$x\$ begin return query select 0::real, null::real, 0::real; end; \$x\$"

rollback_check() {  # the inline rollback after the file: back to the live three-column state
  replica "$1"
  apply_one "$1" "$2" >/dev/null 2>&1 || { echo "APPLY ABORTED"; return; }
  sed -n '/^-- Rollback (inline/,$p' "$2" | grep -E '^-- (ALTER|  CONSTRAINT|DROP) ' | sed 's/^-- //' > "$WORK/rb.sql"
  sed -n '29,157p' "$M197" >> "$WORK/rb.sql"
  grep -q "ADD COLUMN plateau_risk_score" "$WORK/rb.sql" || { echo "the rollback block was not found"; return; }
  psql_db "$1" --single-transaction < "$WORK/rb.sql" >/dev/null 2>"$WORK/rb.err" || { echo "ROLLBACK FAILED: $(head -1 "$WORK/rb.err")"; return; }
  S=$(state_line "$1")
  K=$(psql_db "$1" -c "SELECT count(*) FROM pg_constraint WHERE conname='coach_memory_plateau_risk_score_check'")
  if [ "$S" = "$LIVE_MD5|$LIVE_ACL|true|{search_path=public}|TABLE(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real)" ] && [ "$K" = 1 ]; then
    echo "ROLLBACK RESTORES LIVE"; else echo "ROLLBACK STATE WRONG: $S check=$K"; fi
}

echo "[file] $F"
OUT=$(main_scenario oi606_main "$F"); echo "[main] $OUT"; [ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: main"; exit 1; }
OUT=$(guard_scenario oi606_g1 "$F" "$G1_SETUP"); echo "[G1 value held] $OUT"; [ "$OUT" = "ABORTED, NOTHING CHANGED" ] || { echo "FAIL: G1"; exit 1; }
OUT=$(guard_scenario oi606_g2 "$F" "$G2_SETUP"); echo "[G2 body changed] $OUT"; [ "$OUT" = "ABORTED, NOTHING CHANGED" ] || { echo "FAIL: G2"; exit 1; }
OUT=$(rollback_check oi606_rb "$F"); echo "[R1 rollback] $OUT"; [ "$OUT" = "ROLLBACK RESTORES LIVE" ] || { echo "FAIL: R1"; exit 1; }

SURV=0
mutant() {  # mutant <name> <sed-expression>: killed when main, G1 or G2 does not give its expected answer
  name=$1; expr=$2
  sed "$expr" "$F" > "$WORK/$name.sql"
  if cmp -s "$F" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  M=$(main_scenario oi606_mut "$WORK/$name.sql")
  if [ "$M" != "ALL CASES PASSED" ]; then echo "[mutant] $name: KILLED (main: $M)"; return; fi
  G=$(guard_scenario oi606_mutg1 "$WORK/$name.sql" "$G1_SETUP")
  if [ "$G" != "ABORTED, NOTHING CHANGED" ]; then echo "[mutant] $name: KILLED (G1: $G)"; return; fi
  G=$(guard_scenario oi606_mutg2 "$WORK/$name.sql" "$G2_SETUP")
  if [ "$G" != "ABORTED, NOTHING CHANGED" ]; then echo "[mutant] $name: KILLED (G2: $G)"; return; fi
  echo "[mutant] $name: SURVIVED"; SURV=1
}

mutant M1_no_revoke_anon_auth '/^REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM \(anon\|authenticated\);$/d'
mutant M2_columns_swapped     's/  return query select v_dropout, v_upgrade;/  return query select v_upgrade, v_dropout;/'
mutant M3_no_value_guard      '/IF EXISTS (SELECT 1 FROM public.coach_memory WHERE plateau_risk_score IS NOT NULL) THEN/,/END IF;/d'
mutant M4_wrong_md5           's/IS DISTINCT FROM .5a4599c625fbd8d7d7be6354d38404af. THEN/IS DISTINCT FROM '"'"'00000000000000000000000000000000'"'"' THEN/'
mutant M5_no_md5_guard        '/IF (SELECT md5(prosrc) FROM pg_proc/,/END IF;/d'
mutant M6_no_drop_column      '/^ALTER TABLE public.coach_memory DROP COLUMN plateau_risk_score;$/d'
mutant M7_invoker             's/^ security definer$/ security invoker/'
mutant M8_no_path             "/^ set search_path to 'public'\$/d"
mutant M9_missing_user_null   's/    return query select 0::real, 0::real;/    return query select null::real, 0::real;/'
mutant M10_dropout_weight     's/      0.4 \* greatest/      0.5 * greatest/'

if [ "$SURV" -ne 0 ]; then echo "FAIL: a mutant survived"; exit 1; fi
echo "PASS: main, G1, G2, R1 green; every mutant killed"
