#!/usr/bin/env bash
# test/sql/coach_signals_no_plateau_local.sh
#
# Local proof of the 4d-i migration (OI-538 Landing 4d-i, diagnose 65d0a1): reviewed as the draft
# test/sql/coach_signals_no_plateau_draft.sql and copied byte for byte to
# supabase/migrations/197_coach_signals_no_plateau.sql. LOCAL ONLY: it creates and drops databases inside ONE docker
# container whose name must be on the allowlist below, and it never takes a host or URL argument, so it cannot reach the
# live project.
#
#   sh test/sql/coach_signals_no_plateau_local.sh [migration-file]   # default: migration 197; pass a copy to try a mutant
#
# Steps: (1) container l4d-pgtest (public.ecr.aws/supabase/postgres:17.6.1.084, 127.0.0.1:54340) is started if absent;
# (2) a replica: the tables the function reads, coach_memory with its updated_at trigger and three seeded rows, the OLD
# live body (test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql) installed under its real name AND as
# public.compute_coach_signals_old; (3) the migration file with --single-transaction (its self-check can abort it);
# (4) the cases file; (5) mutants, each one change to the migration file on a fresh replica: each must abort the apply
# or fail a case.
set -eu

CONTAINER=l4d-pgtest
case "$CONTAINER" in l4d-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FN="${1:-$ROOT/supabase/migrations/197_coach_signals_no_plateau.sql}"
OLD="$ROOT/test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql"
CASES="$ROOT/test/sql/coach_signals_no_plateau_local_cases.sql"
CLOCK="$ROOT/test/sql/coach_signals_no_plateau_clock_cases.sql"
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

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.workout_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL);
CREATE TABLE public.ai_coach_interactions (id bigserial PRIMARY KEY, user_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE public.weight_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, weight_kg numeric);
CREATE TABLE public.sleep_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, duration_hrs numeric);
CREATE TABLE public.user_profile (user_id uuid PRIMARY KEY, daily_calories int);
CREATE TABLE public.nutrition_logs (id bigserial PRIMARY KEY, user_id uuid NOT NULL, date date NOT NULL, total_calories numeric);
CREATE TABLE public.subscriptions (id bigserial PRIMARY KEY, user_id uuid NOT NULL, status text, end_date timestamptz);
CREATE TABLE public.user_progress (user_id uuid PRIMARY KEY, current_streak_weeks int);
CREATE TABLE public.coach_memory (user_id uuid PRIMARY KEY, dropout_risk_score real, plateau_risk_score real,
  pro_upgrade_probability real, signals_computed_at timestamptz, coach_notes text,
  updated_at timestamptz NOT NULL DEFAULT now());
-- As trg_coach_memory_touch (027_create_coach_memory.sql): every UPDATE stamps updated_at.
CREATE FUNCTION public.coach_memory_touch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at := now(); RETURN NEW; END $$;
CREATE TRIGGER trg_coach_memory_touch BEFORE UPDATE ON public.coach_memory FOR EACH ROW EXECUTE FUNCTION public.coach_memory_touch();
-- Every column holds a value (hermes HA F1: a reset that also wrote another column must show in C9).
INSERT INTO public.coach_memory (user_id, dropout_risk_score, plateau_risk_score, pro_upgrade_probability,
  signals_computed_at, coach_notes, updated_at) VALUES
  ('00000000-0000-0000-0000-0000000000c1', 0.42, 1.0, 0.33, '2026-01-02 00:00:00+00', 'n1', '2026-01-01 00:00:00+00'),
  ('00000000-0000-0000-0000-0000000000c2', 0.10, 0.5, 0.66, '2026-01-02 00:00:00+00', 'n2', '2026-01-01 00:00:00+00'),
  ('00000000-0000-0000-0000-0000000000c3', 0.20, NULL, 1.0, '2026-01-02 00:00:00+00', 'n3', '2026-01-01 00:00:00+00');
-- The clock seam of the clocked copy (run_clock): the setting test.now when set, else now().
CREATE FUNCTION public.test_now() RETURNS timestamptz LANGUAGE sql STABLE
  AS $$ SELECT coalesce(nullif(current_setting('test.now', true), '')::timestamptz, now()) $$;
SQL
  # The live body as it is before the migration (its ACL as live: postgres + service_role only).
  psql_db "$1" --single-transaction < "$OLD" >/dev/null
  psql_db "$1" -c "REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM PUBLIC, anon, authenticated; GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;" >/dev/null
  sed 's/public\.compute_coach_signals_for_user(/public.compute_coach_signals_old(/' "$OLD" > "$WORK/old_renamed.sql"
  if cmp -s "$OLD" "$WORK/old_renamed.sql"; then echo "FAIL: the old body was not renamed"; exit 1; fi
  psql_db "$1" --single-transaction < "$WORK/old_renamed.sql" >/dev/null
}

run_cases() {
  psql_db "$1" < "$CASES" > "$WORK/cases.out" 2>&1 || true
  if tail -1 "$WORK/cases.out" | grep -qx "ALL CASES PASSED"; then echo "ALL CASES PASSED"
  else grep -m1 -E "FAIL|ERROR" "$WORK/cases.out" || tail -1 "$WORK/cases.out"; fi
}

# The clocked run (B-pass seat A F2): a copy of <file> with every now() read through public.test_now(), applied to a
# fresh replica, and the clock cases at 02:00 IST (UTC is still the day before) and at 12:00 IST.
run_clock() {  # run_clock <db> <file>
  sed 's/now()/public.test_now()/g' "$2" > "$WORK/clocked.sql"
  if cmp -s "$2" "$WORK/clocked.sql"; then echo "FAIL: the clocked copy has no now()"; return; fi
  replica "$1"
  if ! psql_db "$1" --single-transaction < "$WORK/clocked.sql" > "$WORK/clocked.apply" 2>&1; then
    echo "APPLY ABORTED"; return
  fi
  for inst in '2026-12-02 02:00:00+05:30' '2026-12-02 12:00:00+05:30'; do
    psql_db "$1" -v inst="$inst" < "$CLOCK" > "$WORK/clock.out" 2>&1 || true
    if ! tail -1 "$WORK/clock.out" | grep -qx "ALL CLOCK CASES PASSED"; then
      grep -m1 -E "FAIL|ERROR" "$WORK/clock.out" || tail -1 "$WORK/clock.out"; return
    fi
  done
  echo "ALL CLOCK CASES PASSED"
}

echo "[build] l4d_new = replica + $(basename "$FN")"
replica l4d_new
psql_db l4d_new --single-transaction < "$FN" >/dev/null
OUT=$(run_cases l4d_new)
echo "[cases] $OUT"
[ "$OUT" = "ALL CASES PASSED" ] || { echo "FAIL: cases on the migration"; exit 1; }
OUT=$(run_clock l4d_clk "$FN")
echo "[clock] $OUT"
[ "$OUT" = "ALL CLOCK CASES PASSED" ] || { echo "FAIL: clock cases on the migration"; exit 1; }

SURV=0
mutant() {  # mutant <name> <sed-expression>
  name=$1; expr=$2
  sed "$expr" "$FN" > "$WORK/$name.sql"
  if cmp -s "$FN" "$WORK/$name.sql"; then echo "INVALID MUTANT $name: sed changed nothing"; exit 1; fi
  replica l4d_mut
  if ! psql_db l4d_mut --single-transaction < "$WORK/$name.sql" > "$WORK/$name.apply" 2>&1; then
    echo "[mutant] $name: KILLED (apply aborted: $(grep -o 'compute_coach_signals_for_user: [^"]*' "$WORK/$name.apply" | head -1))"
    return
  fi
  R=$(run_cases l4d_mut)
  if [ "$R" = "ALL CASES PASSED" ]; then
    R=$(run_clock l4d_mutclk "$WORK/$name.sql")
    if [ "$R" = "ALL CLOCK CASES PASSED" ]; then echo "[mutant] $name: SURVIVED"; SURV=1; return 0; fi
    echo "[mutant] $name: KILLED (clock: $R)"; return 0
  fi
  echo "[mutant] $name: KILLED ($R)"
}

mutant P1_plateau_back      's/  return query select v_dropout, null::real, v_upgrade;/  return query select v_dropout, 0.5::real, v_upgrade;/'
mutant P2_early_return_zero 's/    return query select 0::real, null::real, 0::real;/    return query select 0::real, 0::real, 0::real;/'
mutant P3_no_score_reset    's/   SET plateau_risk_score = NULL/   SET plateau_risk_score = plateau_risk_score/'
mutant P4_reset_every_row   's/ WHERE plateau_risk_score IS NOT NULL;/ WHERE true;/'
mutant W1_utc_now_window    's/    and date >= v_today - 7;/    and date >= (now() - interval '"'"'7 days'"'"')::date - 1;/'
mutant W2_history_lo        's/    and date >= v_today - 35/    and date >= v_today - 34/'
mutant W3_history_hi        's/    and date <  v_today - 7;/    and date <= v_today - 7;/'
mutant W4_utc_today         "s/  v_today               date := (now() at time zone 'Asia\/Kolkata')::date;/  v_today               date := (now() at time zone 'Asia\/Kolkata')::date - 1;/"
mutant W5_weigh_days        's/(v_today - max(date) filter (where date <= v_today))::numeric/(v_today - max(date) filter (where date <= v_today) + 1)::numeric/'
mutant W6_utc_day           "s/  v_today               date := (now() at time zone 'Asia\/Kolkata')::date;/  v_today               date := (now() at time zone 'UTC')::date;/"
mutant W7_sleep_window      '/from public.sleep_logs/,/and date >= v_today - 7;/s/    and date >= v_today - 7;/    and date >= v_today - 8;/'
mutant W7b_sleep_narrow     '/from public.sleep_logs/,/and date >= v_today - 7;/s/    and date >= v_today - 7;/    and date >= v_today - 6;/'
mutant W9_divisor           's/  select count(\*)::numeric \/ 4.0/  select count(*)::numeric \/ 5.0/'
mutant S1_sub_status        "/      and status = 'active'$/d"
mutant S2_sub_end           "s/      and end_date > now()$/      and end_date > now() - interval '1 day'/"
mutant S3_silence_cap       's/    + 0.3 \* least(1.0,/    + 0.3 * least(2.0,/'
mutant S4_msg_window        "s/      and created_at >= now() - interval '7 days';/      and created_at >= now() - interval '8 days';/"
mutant S5_trial_gate        's/    if v_trial_days_remaining < 8 then/    if v_trial_days_remaining < 7 then/'
mutant S6_trial_length      's/      30 - extract(epoch from now() - v_account_created)/      31 - extract(epoch from now() - v_account_created)/'
mutant P5_missing_user_null 's/    return query select 0::real, null::real, 0::real;/    return query select null::real, null::real, null::real;/'
mutant P6_missing_user_none 's/    return query select 0::real, null::real, 0::real;/    null;/'
mutant G3_extra_config      "s/^ set search_path to 'public'$/ set search_path to 'public'\n set work_mem to '8MB'/"
mutant R1_reset_wider        's/   SET plateau_risk_score = NULL$/   SET plateau_risk_score = NULL, pro_upgrade_probability = 0/'
mutant M1_msg_divisor       's/    select count(id)::numeric \/ 7.0/    select count(id)::numeric \/ 7.5/'
mutant P7_missing_user_two  '/^    return query select 0::real, null::real, 0::real;$/{n;/^    return;$/d}'
mutant W10_future_counted   's/max(date) filter (where date <= v_today)/max(date)/'
mutant W11_future_as_today  's/(v_today - max(date) filter (where date <= v_today))::numeric/(case when max(date) > v_today then 0 else v_today - max(date) end)::numeric/'
mutant F1_no_floor          's/  v_dropout := greatest(0, coalesce(v_dropout, 0))::real;/  v_dropout := coalesce(v_dropout, 0)::real;/'
mutant G4_extra_grantee     's/^GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;$/&\nGRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO supabase_admin;/'
mutant D1_weight_04         's/      0.4 \* greatest/      0.5 * greatest/'
mutant D2_weight_03         's/    + 0.3 \* least/    + 0.35 * least/'
mutant D3_weight_02         's/    + 0.2 \* least/    + 0.25 * least/'
mutant D4_weight_01         's/    + 0.1 \* greatest/    + 0.15 * greatest/'
mutant D5_no_weigh_default  's/coalesce(v_days_no_weigh, 14) \/ 14.0/coalesce(v_days_no_weigh, 13) \/ 14.0/'
mutant U1_trial_edge        's/    if v_trial_days_remaining < 8 then/    if v_trial_days_remaining <= 8 then/'
mutant U2_msgs_edge         's/    if coalesce(v_msgs_per_day_7d, 0) > 10 then/    if coalesce(v_msgs_per_day_7d, 0) >= 10 then/'
mutant U3_streak_edge       's/    if v_current_streak_weeks > 2 then/    if v_current_streak_weeks >= 2 then/'
mutant U4_two_gates         's/      when v_pro_gates_met = 2 then 0.66/      when v_pro_gates_met = 2 then 0.67/'
mutant U5_paid_zero         's/    v_upgrade := 0;/    v_upgrade := 0.33;/'
mutant G1_invoker           's/^ security definer$/ security invoker/'
mutant G2_no_path           "/^ set search_path to 'public'$/d"
# Equivalent, not run (stated): dropping any one REVOKE (PUBLIC, anon, authenticated): the live ACL has no entry for
# them and CREATE OR REPLACE keeps the ACL, so the restated revokes change nothing on this function (measured: both
# deletions SURVIVED on 2026-12-02 with the self-check and C10 green); they are pinned by source in
# test/contracts/coach_signals_no_plateau_migration_test.dart. count(id) -> count(*) changes no value (id is NOT NULL);
# it is pinned by the same contract test and by scripts/check_usage_counter_source.dart. Dropping the GRANT to
# service_role: the replica's default privileges (as Supabase's) grant it.

if [ "$SURV" -ne 0 ]; then echo "FAIL: a mutant survived"; exit 1; fi
echo "PASS: cases green on the migration; every mutant killed"
