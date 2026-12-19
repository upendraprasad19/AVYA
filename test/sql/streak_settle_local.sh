#!/usr/bin/env bash
# Local rehearsal of the OI-674 function settle_streak_freezes (plan
# docs/plans/streak-freeze-spend-integrity.md, section 6.1, cases S1-S41; S42-S46 from the code review of PR 501) in a
# throwaway supabase/postgres container. Never touches prod.
#
# Fixture: minimal public.user_progress / subscriptions /
# workout_schedule_completions / user_schedule_weeks / user_workout_plan with the
# live shape of the columns the function reads, and update_streak_progress with
# the LIVE body (migration 115's) so the file's CREATE OR REPLACE is tested as a
# replace. Then the SQL file is applied VERBATIM, twice.
#
# Each case uses a fresh user. The rule is exercised through the inner function
# _settle_streak_freezes_at (user and clock as arguments) so "now" is pinned;
# the public wrapper, its ACL and auth.uid() are exercised in S21.
#
# Reading a result line:
#   <status> v[MM-DD=verdict,...] sp[spent_now] rf[refunded_now] f[flags]
#     flags: c credited, g granted, k clamped, z gap reset
#   <available>|<ledger>|<stamp>|<grant done>|<gap date>|<server owned>|<version>
#
# Usage: bash test/sql/streak_settle_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/streak_settle_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The migration once it exists (after the founder's apply go), else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_streak_settle.sql 2>/dev/null | head -1)"
[ -n "$DEFAULT_SQL" ] || DEFAULT_SQL="$HERE/streak_settle_draft.sql"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="${STREAK_SETTLE_CONTAINER:-oi674-pgtest}"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
echo "rehearsing: $FSQL"
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || { echo "docker run failed"; exit 2; }
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "postgres did not become ready"; exit 2; }

pg <<'SQL' || { echo "fixture failed"; exit 2; }
CREATE TABLE public.user_progress (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE,
  streak_freezes_available integer NOT NULL DEFAULT 1,
  streak_freezes_used_dates text[] NOT NULL DEFAULT ARRAY[]::text[],
  streak_freezes_last_refill date,
  streak_progress_version bigint NOT NULL DEFAULT 0,
  streak_freezes_first_pro_grant_done boolean NOT NULL DEFAULT false,
  current_streak_days integer,
  CONSTRAINT user_progress_streak_freezes_available_range
    CHECK (streak_freezes_available >= 0 AND streak_freezes_available <= 3)
);
ALTER TABLE public.user_progress ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  plan text,
  status text,
  end_date timestamptz,
  created_at timestamptz DEFAULT now()
);
ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.workout_schedule_completions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  scheduled_date date NOT NULL,
  workout_name text,
  duration_seconds integer,
  completed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, scheduled_date)
);
ALTER TABLE public.workout_schedule_completions ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.user_schedule_weeks (
  user_id uuid NOT NULL,
  week_start date NOT NULL,
  days jsonb NOT NULL,
  updated_at timestamptz DEFAULT now(),
  PRIMARY KEY (user_id, week_start)
);
ALTER TABLE public.user_schedule_weeks ENABLE ROW LEVEL SECURITY;
CREATE TABLE public.user_workout_plan (
  user_id uuid PRIMARY KEY,
  plan jsonb,
  weeks jsonb,
  updated_at timestamptz DEFAULT now()
);
ALTER TABLE public.user_workout_plan ENABLE ROW LEVEL SECURITY;
-- Supabase's default privileges grant EXECUTE on new public functions to anon and
-- authenticated directly; reproduce that so the file's REVOKEs are tested.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;

-- update_streak_progress with the LIVE body (pg_get_functiondef, 2026-12-11 = migration 115).
CREATE OR REPLACE FUNCTION public.update_streak_progress(p_user_id uuid, p_expected_version bigint, p_freezes_available integer, p_freeze_used_dates text[], p_freezes_last_refill text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_current_version BIGINT;
  v_new_version BIGINT;
BEGIN
  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'p_user_id must not be null';
  END IF;
  IF auth.uid() IS NOT NULL AND p_user_id <> auth.uid() THEN
    RAISE EXCEPTION 'cross-account streak write blocked (caller % != target %)',
      auth.uid(), p_user_id;
  END IF;

  SELECT streak_progress_version INTO v_current_version
    FROM public.user_progress
    WHERE user_id = p_user_id
    FOR UPDATE;

  IF NOT FOUND THEN
    IF p_expected_version IS NULL OR p_expected_version <> 0 THEN
      RETURN NULL;
    END IF;
    INSERT INTO public.user_progress (
      user_id,
      streak_freezes_available,
      streak_freezes_used_dates,
      streak_freezes_last_refill,
      streak_progress_version
    ) VALUES (
      p_user_id,
      COALESCE(p_freezes_available, 1),
      COALESCE(p_freeze_used_dates, ARRAY[]::text[]),
      p_freezes_last_refill::date,
      1
    )
    ON CONFLICT (user_id) DO NOTHING;

    IF NOT FOUND THEN
      RETURN NULL;
    END IF;
    RETURN 1;
  END IF;

  IF p_expected_version IS NULL OR v_current_version <> p_expected_version THEN
    RETURN NULL;
  END IF;

  v_new_version := v_current_version + 1;
  UPDATE public.user_progress
    SET streak_freezes_available = COALESCE(p_freezes_available, streak_freezes_available),
        streak_freezes_used_dates = COALESCE(p_freeze_used_dates, streak_freezes_used_dates),
        streak_freezes_last_refill =
          COALESCE(p_freezes_last_refill::date, streak_freezes_last_refill),
        streak_progress_version = v_new_version
    WHERE user_id = p_user_id
      AND streak_progress_version = p_expected_version;
  RETURN v_new_version;
END;
$function$;
REVOKE ALL ON FUNCTION public.update_streak_progress(uuid, bigint, integer, text[], text) FROM PUBLIC, anon;

CREATE SCHEMA t;
CREATE TABLE t.pins AS
  SELECT p.prosecdef, p.proconfig::text AS proconfig, p.proacl::text AS proacl
  FROM pg_proc p WHERE p.oid = 'public.update_streak_progress(uuid,bigint,integer,text[],text)'::regprocedure;

-- Test helpers (each returns '' so a psql -t -A run prints nothing for it).
CREATE FUNCTION t.up(p_u uuid, p_avail int, p_used text[], p_stamp date, p_grant boolean DEFAULT false)
RETURNS text LANGUAGE sql AS $$
  INSERT INTO public.user_progress (user_id, streak_freezes_available, streak_freezes_used_dates,
                                    streak_freezes_last_refill, streak_freezes_first_pro_grant_done)
  VALUES (p_u, p_avail, p_used, p_stamp, p_grant);
  SELECT ''::text;
$$;
CREATE FUNCTION t.done(p_u uuid, p_d date, p_at timestamptz) RETURNS text LANGUAGE sql AS $$
  INSERT INTO public.workout_schedule_completions (user_id, scheduled_date, workout_name, duration_seconds, completed_at)
  VALUES (p_u, p_d, 'Push + Core', 3000, p_at);
  SELECT ''::text;
$$;
CREATE FUNCTION t.day(p_u uuid, p_d date, p_row jsonb, p_listed boolean DEFAULT true) RETURNS text LANGUAGE sql AS $$
  INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
  VALUES (p_u, date_trunc('week', p_d::timestamp)::date,
          jsonb_build_object('schedule_' || to_char(p_d, 'YYYY-MM-DD'), p_row))
  ON CONFLICT (user_id, week_start) DO UPDATE SET days = public.user_schedule_weeks.days || excluded.days;
  INSERT INTO public.user_workout_plan (user_id, plan, weeks)
  VALUES (p_u, '{}'::jsonb,
          CASE WHEN p_listed THEN jsonb_build_array(to_char(date_trunc('week', p_d::timestamp)::date, 'YYYY-MM-DD'))
               ELSE '[]'::jsonb END)
  ON CONFLICT (user_id) DO UPDATE SET weeks = CASE WHEN p_listed
       THEN public.user_workout_plan.weeks || excluded.weeks ELSE public.user_workout_plan.weeks END;
  SELECT ''::text;
$$;
CREATE FUNCTION t.sub(p_u uuid, p_status text, p_end timestamptz, p_created timestamptz, p_plan text DEFAULT 'monthly')
RETURNS text LANGUAGE sql AS $$
  INSERT INTO public.subscriptions (user_id, plan, status, end_date, created_at)
  VALUES (p_u, p_plan, p_status, p_end, p_created);
  SELECT ''::text;
$$;
CREATE FUNCTION t.ms(p_at timestamptz) RETURNS bigint LANGUAGE sql AS $$
  SELECT (extract(epoch FROM p_at) * 1000)::bigint
$$;
-- candidates: 'MM-DD' or 'MM-DD!' (local_newer true), year 2026, comma separated.
CREATE FUNCTION t.c(p text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('d', '2026-' || rtrim(x, '!'), 'local_newer', x LIKE '%!')), '[]'::jsonb)
  FROM unnest(string_to_array(p, ',')) AS x WHERE x <> ''
$$;
CREATE FUNCTION t.sum(j jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT CASE WHEN j ->> 'status' <> 'ok' THEN j ->> 'status' ELSE
    'ok v[' || coalesce((SELECT string_agg(substr(e ->> 'd', 6) || '=' || coalesce(e ->> 'verdict', 'NULL'), ',' ORDER BY ord)
                         FROM jsonb_array_elements(j -> 'verdicts') WITH ORDINALITY AS x(e, ord)), '')
    || '] sp[' || coalesce((SELECT string_agg(substr(e, 6), ',' ORDER BY ord)
                            FROM jsonb_array_elements_text(j -> 'spent_now') WITH ORDINALITY AS x(e, ord)), '')
    || '] rf[' || coalesce((SELECT string_agg(substr(e, 6), ',' ORDER BY ord)
                            FROM jsonb_array_elements_text(j -> 'refunded_now') WITH ORDINALITY AS x(e, ord)), '')
    || '] f[' || CASE WHEN (j ->> 'credited')::boolean THEN 'c' ELSE '' END
              || CASE WHEN (j ->> 'granted')::boolean THEN 'g' ELSE '' END
              || CASE WHEN (j ->> 'clamped')::boolean THEN 'k' ELSE '' END
              || CASE WHEN (j ->> 'gap_reset')::boolean THEN 'z' ELSE '' END || ']' END
$$;
CREATE FUNCTION t.r(p_u uuid) RETURNS text LANGUAGE sql AS $$
  SELECT coalesce((SELECT up.streak_freezes_available || '|' || array_to_string(up.streak_freezes_used_dates, ',')
         || '|' || coalesce(up.streak_freezes_last_refill::text, '-')
         || '|' || CASE WHEN up.streak_freezes_first_pro_grant_done THEN 't' ELSE 'f' END
         || '|' || coalesce((to_jsonb(up) ->> 'streak_freezes_last_gap_reset'), '-')
         || '|' || coalesce(left(to_jsonb(up) ->> 'streak_freezes_server_owned', 1), '?')
         || '|' || up.streak_progress_version
    FROM public.user_progress up WHERE up.user_id = p_u), 'NO ROW')
$$;
SQL

pg < "$FSQL" || { echo "the SQL file failed to apply"; exit 2; }
pg < "$FSQL" || { echo "the SQL file is not re-runnable"; exit 2; }
# The refund replay (the migration *_streak_settle_refund_replay.sql, else its draft): replaces the
# inner function of the file above, so every case below runs the EFFECTIVE function.
RSQL_DEFAULT="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_streak_settle_refund_replay.sql 2>/dev/null | head -1)"
[ -n "$RSQL_DEFAULT" ] || RSQL_DEFAULT="$HERE/streak_refund_replay_draft.sql"
RSQL="${RSQL:-$RSQL_DEFAULT}"
[ -f "$RSQL" ] || { echo "MISSING FILE: $RSQL"; exit 2; }
echo "rehearsing: $RSQL"
pg < "$RSQL" || { echo "the refund replay file failed to apply"; exit 2; }
pg < "$RSQL" || { echo "the refund replay file is not re-runnable"; exit 2; }

pg <<'SQL' || { echo "helper t.s failed"; exit 2; }
-- The settle call with the clock pinned; the device's date is the server's unless given.
CREATE FUNCTION t.s(p_u uuid, p_now timestamptz, p_c jsonb, p_gap date DEFAULT NULL, p_client date DEFAULT NULL,
                    p_ready boolean DEFAULT true)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT public._settle_streak_freezes_at(p_u, p_now,
           coalesce(p_client, (p_now AT TIME ZONE 'Asia/Kolkata')::date), p_c, p_gap, p_ready)
$$;
SQL

check() { # $1 name, $2 expected, $3 actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "       expected [$2]"; echo "       got      [$3]"; FAILS=$((FAILS + 1)); fi
}

# Thursday 2026-12-10 noon IST (this week's Monday = 2026-12-07, last week's = 2026-11-30),
# and Monday 2026-12-07 noon IST.
PRE="select gen_random_uuid() as u \\gset
\\set thu '2026-12-10 12:00:00+05:30'
\\set mon '2026-12-07 12:00:00+05:30'"

run() { # $1 name, $2 expected (output lines joined by ';'); the case's SQL on stdin
  local out
  out=$( { printf '%s\n' "$PRE"; cat; } | pg -t -A 2>&1 | grep -v -e '^$' -e '^CONTEXT:' | paste -sd';' -)
  check "$1" "$2" "$out"
}

# ---------------------------------------------------------------- verdicts
run "S1 a miss with stock is spent" "ok v[12-09=spent] sp[12-09] rf[] f[];0|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
SQL

run "S2 a completion (any time) is completed, nothing spent" "ok v[12-09=completed] sp[] rf[] f[];1|2026-12-09T07:00:00.000Z|3000|Push + Core;1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.done(:'u', '2026-12-09', '2026-12-09 12:30:00+05:30');
select t.s(:'u', :'thu', t.c('12-09')) as j \gset
select t.sum(:'j');
select jsonb_array_length((:'j')::jsonb -> 'completions') || '|' || ((:'j')::jsonb #>> '{completions,0,completed_at}')
       || '|' || ((:'j')::jsonb #>> '{completions,0,duration_seconds}') || '|' || ((:'j')::jsonb #>> '{completions,0,workout_name}');
select t.r(:'u');
SQL

run "S2b a completion stamped days later is still completed" "ok v[12-03=completed] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.done(:'u', '2026-12-03', '2026-12-09 12:30:00+05:30');
select t.sum(t.s(:'u', '2026-12-06 12:00:00+05:30', t.c('12-03')));
SQL

run "S3 cloud day rest / off / moved / dropped (unstamped), local not newer: not_workout" "ok v[12-09=not_workout,12-08=not_workout,12-07=not_workout,12-05=not_workout,12-04=not_workout] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', '{"type":"rest","status":"planned"}');
select t.day(:'u', '2026-12-08', '{"type":"workout","status":"moved"}');
select t.day(:'u', '2026-12-07', '{"type":"off"}');
select t.day(:'u', '2026-12-05', '{"type":"workout","status":"dropped"}');
select t.day(:'u', '2026-12-04', '{"type":"workout","status":"rest"}');
select t.sum(t.s(:'u', '2026-12-10 12:00:00+05:30', t.c('12-09,12-08,12-07,12-05,12-04'), null, null));
select t.r(:'u');
SQL

run "S4a local newer + cloud day rest: unknown, the pass stops, nothing spent" "ok v[12-09=unknown,12-08=after_unknown] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', '{"type":"rest"}');
select t.sum(t.s(:'u', :'thu', t.c('12-09!,12-08')));
select t.r(:'u');
SQL

run "S4b local newer + cloud day absent: unknown" "ok v[12-09=unknown,12-08=after_unknown] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-09!,12-08')));
select t.r(:'u');
SQL

run "S4c local newer + cloud day a planned workout: spent (the cloud confirms it)" "ok v[12-09=spent] sp[12-09] rf[] f[];0|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', '{"type":"workout","status":"planned"}');
select t.sum(t.s(:'u', :'thu', t.c('12-09!')));
select t.r(:'u');
SQL

run "S4d local newer but a completion exists: completed" "ok v[12-09=completed] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.done(:'u', '2026-12-09', '2026-12-09 12:30:00+05:30');
select t.sum(t.s(:'u', :'thu', t.c('12-09!')));
SQL

run "S5 two misses one freeze: newest spent, next no_stock, older beyond_break" "ok v[12-09=spent,12-08=no_stock,12-07=beyond_break] sp[12-09] rf[] f[];0|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-08,12-07')));
select t.r(:'u');
SQL

run "S5b a covered date stays covered and costs nothing" "ok v[12-09=covered,12-08=spent] sp[12-08] rf[] f[];0|2026-12-09,2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{2026-12-09}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-08')));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- settle, then credit
run "S6 Monday, Saturday miss, credit due: Saturday paid from old stock, then +1" "ok v[12-05=spent] sp[12-05] rf[] f[c];1|2026-12-05|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'mon', t.c('12-05')));
select t.r(:'u');
SQL

run "S6b Monday, Saturday miss, credit due, stock 0: the new credit does NOT pay last week" "ok v[12-05=no_stock] sp[] rf[] f[c];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'mon', t.c('12-05')));
select t.r(:'u');
SQL

run "S7 this Monday missed, credit due, stock 0: credit, then spent" "ok v[12-07=spent] sp[12-07] rf[] f[c];0|2026-12-07|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', t.c('12-07')));
select t.r(:'u');
SQL

run "S8 null stamp: every candidate in pass 1, then the credit" "ok v[12-08=spent,12-03=no_stock] sp[12-08] rf[] f[c];1|2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', null);
select t.sum(t.s(:'u', :'thu', t.c('12-08,12-03')));
select t.r(:'u');
SQL

run "S9 future stamp: nothing unfundable, no credit" "ok v[12-09=spent,12-01=spent] sp[12-09,12-01] rf[] f[];0|2026-12-09,2026-12-01|2026-12-14|t|-|t|1" <<'SQL'
select t.up(:'u', 2, '{}', '2026-12-14', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-01')));
select t.r(:'u');
SQL

run "S10 a day before the stamped Monday is unfundable and stops the pass" "ok v[12-09=spent,12-05=unfundable,12-04=beyond_break] sp[12-09] rf[] f[];1|2026-12-09|2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 2, '{}', '2026-12-07', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-05,12-04')));
select t.r(:'u');
SQL

run "S11 clock mismatch: answer only, row untouched" "clock_mismatch|2026-12-10;1||2026-11-30|f|-|f|0" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select (j ->> 'status') || '|' || (j ->> 'server_ist_date') from t.s(:'u', :'thu', t.c('12-09'), null, '2026-12-09') as j;
select t.r(:'u');
SQL

run "S11b clock mismatch / null client date with no row: no row inserted" "clock_mismatch;clock_mismatch;NO ROW" <<'SQL'
select t.sum(t.s(:'u', :'thu', t.c('12-09'), '2026-12-09', '2026-12-11'));
select t.sum(public._settle_streak_freezes_at(:'u', :'thu', null, t.c('12-09'), null));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- refunds
run "S12a refund: the day was completed on the day; a second call changes nothing" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1;ok v[] sp[] rf[] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S12b refund: completed 00:20 the next day (inside the 06:00 window)" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-09 00:20:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S12c no refund: completed 07:00 the next day; nor stamped the day before" "ok v[] sp[] rf[] f[];0|2026-12-08,2026-12-05|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08,2026-12-05}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-09 07:00:00+05:30');
select t.done(:'u', '2026-12-05', '2026-12-04 23:50:00+05:30');
select t.day(:'u', '2026-12-06', '{"type":"rest","status":"planned"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S12d the window edges: 00:00 of the day pays, 06:00 next day does not; with room left a marked date is not paid twice" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,2026-12-05,refund:2026-12-08|2026-12-07|t|-|t|1;ok v[] sp[] rf[] f[];1|2026-12-08,2026-12-05,refund:2026-12-08|2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08,2026-12-05}', '2026-12-07', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-01-01');
select t.done(:'u', '2026-12-08', '2026-12-08 00:00:00+05:30');
select t.done(:'u', '2026-12-05', '2026-12-06 06:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S12e a spend dated today is not refunded (the day is not over)" "ok v[] sp[] rf[] f[];0|2026-12-10|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-10}', '2026-12-07');
select t.done(:'u', '2026-12-10', '2026-12-10 09:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S13 refund at the cap: owed (no marker); after a spend it is paid and marked" "ok v[] sp[] rf[] f[];1|2026-12-08|2026-12-07|f|-|t|1;ok v[12-09=spent] sp[12-09] rf[] f[];0|2026-12-08,2026-12-09|2026-12-07|f|-|t|2;ok v[] sp[] rf[12-08] f[];1|2026-12-08,2026-12-09,refund:2026-12-08|2026-12-07|f|-|t|3" <<'SQL'
select t.up(:'u', 1, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S14a refund: the day was moved away before it ended (arranged_at_ms)" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'rest', 'arranged_at_ms', t.ms('2026-12-08 09:00:00+05:30')));
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S14b refund: status moved, arranged 23:59 on the day" "ok v[] sp[] rf[12-08] f[]" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'workout', 'status', 'moved', 'arranged_at_ms', t.ms('2026-12-08 23:59:00+05:30')));
select t.sum(t.s(:'u', :'thu', '[]'));
SQL

run "S14c no refund: the day was moved after it ended (00:00 next day and later)" "ok v[] sp[] rf[] f[];0|2026-12-08,2026-12-07|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08,2026-12-07}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'rest', 'arranged_at_ms', t.ms('2026-12-09 09:00:00+05:30')));
select t.day(:'u', '2026-12-07', jsonb_build_object('type', 'rest', 'arranged_at_ms', t.ms('2026-12-08 00:00:00+05:30')));
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S14d no refund: a workout row with an arranged stamp is still a miss" "ok v[] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'workout', 'status', 'planned', 'arranged_at_ms', t.ms('2026-12-08 09:00:00+05:30')));
select t.sum(t.s(:'u', :'thu', '[]'));
SQL

run "S15a rescue refund: this week, rescued into a later day of the week" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', '{"type":"rest","rescued_into":"2026-12-09"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S15b no rescue refund: last week; an earlier day; another week; not a rest row" "ok v[] sp[] rf[] f[];0|2026-12-01,2026-12-09,2026-12-08,2026-12-07|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-01,2026-12-09,2026-12-08,2026-12-07}', '2026-12-07');
select t.day(:'u', '2026-12-01', '{"type":"rest","rescued_into":"2026-12-02"}');
select t.day(:'u', '2026-12-09', '{"type":"rest","rescued_into":"2026-12-08"}');
select t.day(:'u', '2026-12-08', '{"type":"rest","rescued_into":"2026-12-14"}');
select t.day(:'u', '2026-12-07', '{"type":"workout","status":"planned","rescued_into":"2026-12-09"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S41 a rest row with no arranged_at_ms (and no rescue) is not refunded" "ok v[] sp[] rf[] f[];0|2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', '{"type":"rest","status":"moved","arranged_at_ms":"1765164600000"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S19 the founder's row: the Dec 10 spend is given back" "ok v[] sp[] rf[12-10] f[];1|2026-10-20,2026-10-24,2026-10-31,2026-11-11,2026-11-16,2026-11-23,2026-11-30,2026-12-10,refund:2026-12-10|2026-12-07|t|-|t|58" <<'SQL'
select t.up(:'u', 0, '{2026-10-20,2026-10-24,2026-10-31,2026-11-11,2026-11-16,2026-11-23,2026-11-30,2026-12-10}', '2026-12-07', true);
update public.user_progress set streak_progress_version = 57 where user_id = :'u';
select t.sub(:'u', 'active', '2027-06-01', '2026-06-01');
select t.done(:'u', '2026-12-10', '2026-12-10 04:28:55+00');
select t.sum(t.s(:'u', '2026-12-11 14:00:00+05:30', '[]'));
select t.r(:'u');
SQL

run "S30 a refund and a spend in one call at stock 0" "ok v[12-09=spent] sp[12-09] rf[12-08] f[];0|2026-12-08,refund:2026-12-08,2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
SQL

run "S30b a refunded day sent again stays covered (never spent twice)" "ok v[12-08=covered] sp[] rf[] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|0" <<'SQL'
select t.up(:'u', 1, '{2026-12-08,refund:2026-12-08}', '2026-12-07');
update public.user_progress set streak_freezes_server_owned = true where user_id = :'u';
select t.sum(t.s(:'u', :'thu', t.c('12-08')));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- tier: grant, clamp, cap
run "S16a first-PRO grant, once" "ok v[] sp[] rf[] f[g];3||2026-12-07|t|-|t|1;ok v[] sp[] rf[] f[];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sub(:'u', 'active', '2027-01-01', '2026-12-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S16b a referral trial row is PRO; an expired or cancelled row is not" "ok v[] sp[] rf[] f[g];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-12-07');
select t.sub(:'u', 'active', '2026-12-12', '2026-12-05', 'referral_trial');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S16c not PRO: active but ended; cancelled with time left" "ok v[] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sub(:'u', 'active', '2026-12-10 11:00:00+05:30', '2026-11-10');
select t.sub(:'u', 'cancelled', '2027-01-01', '2026-11-10');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S16d lapsed and bought again: no second grant" "ok v[] sp[] rf[] f[];0||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-12-07', true);
select t.sub(:'u', 'expired', '2026-10-01', '2026-09-01');
select t.sub(:'u', 'active', '2027-01-01', '2026-12-09');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S17a lapsed 80 hours: clamped to 1" "ok v[] sp[] rf[] f[k];1||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'expired', (:'thu')::timestamptz - interval '80 hours', '2026-10-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S17b lapsed 10 hours: untouched" "ok v[] sp[] rf[] f[];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'expired', (:'thu')::timestamptz - interval '10 hours', '2026-10-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S17c no live row but one created an hour ago: untouched" "ok v[] sp[] rf[] f[];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'expired', '2026-10-01', '2026-09-01');
select t.sub(:'u', 'pending', (:'thu')::timestamptz - interval '30 days', (:'thu')::timestamptz - interval '1 hour');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S17d no subscription row at all, stock 2: clamped; stock 1 is not a clamp" "ok v[] sp[] rf[] f[k];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 2, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S36 lapsed 10 hours, stock 3, a miss: spent from 3" "ok v[12-09=spent] sp[12-09] rf[] f[];2|2026-12-09|2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'expired', (:'thu')::timestamptz - interval '10 hours', '2026-10-01');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
SQL

run "S20a free cap: the weekly credit stops at 1" "ok v[] sp[] rf[] f[c];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S20b PRO cap: 1 -> 2, and 3 stays 3" "ok v[] sp[] rf[] f[c];2||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S20c PRO at 3: the credit stamps and stays 3" "ok v[] sp[] rf[] f[c];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-11-30', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S34 count above the cap (3, cap 1, lapsed 10 h): a credit and an owed refund leave 3" "ok v[] sp[] rf[] f[c];3|2026-12-08|2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{2026-12-08}', '2026-11-30', true);
select t.sub(:'u', 'expired', (:'thu')::timestamptz - interval '10 hours', '2026-10-01');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- gap reset
run "S18a gap reset once; a replay and an older date change nothing" "ok v[] sp[] rf[] f[z];0||2026-12-07|f|2026-12-09|t|1;ok v[] sp[] rf[] f[];ok v[] sp[] rf[] f[];0||2026-12-07|f|2026-12-09|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-09'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-09'));
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-08'));
select t.r(:'u');
SQL

run "S18b a replay after an intervening credit does not zero the credit" "ok v[] sp[] rf[] f[z];0||2026-11-30|f|2026-12-05|t|1;ok v[] sp[] rf[] f[c];ok v[] sp[] rf[] f[];1||2026-12-07|f|2026-12-05|t|2" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', '2026-12-06 12:00:00+05:30', '[]', '2026-12-05'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-05'));
select t.r(:'u');
SQL

run "S18c a FIRST delivery after a later credit stores the date and does not zero" "ok v[] sp[] rf[] f[];1||2026-12-07|f|2026-12-05|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-05'));
select t.r(:'u');
SQL

run "S18d a gap date in the future or older than a year is ignored" "ok v[] sp[] rf[] f[];ok v[] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-11'));
select t.sum(t.s(:'u', :'thu', '[]', '2025-12-01'));
select t.r(:'u');
SQL

run "S18e the gap reset in the same call as the credit: zero, then +1" "ok v[] sp[] rf[] f[cz];1||2026-12-07|f|2026-12-08|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-08'));
select t.r(:'u');
SQL

run "S28 grant and gap reset in one call: 0, flag true" "ok v[] sp[] rf[] f[gz];0||2026-12-07|t|2026-12-09|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sub(:'u', 'active', '2027-01-01', '2026-12-01');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-09'));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- input, ledger, row
run "S25 input: NULL, non-array, bad members, duplicates, today / future / too old" "ok v[] sp[] rf[] f[];ok v[] sp[] rf[] f[];ok v[] sp[] rf[] f[];ok v[12-09=unknown] sp[] rf[] f[];ok v[] sp[] rf[] f[];1||2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', null));
select t.sum(t.s(:'u', :'thu', '{"d":"2026-12-09"}'));
select t.sum(t.s(:'u', :'thu', '[null, 7, "2026-12-09", [], {"d":null}, {"d":"2026-13-45"}, {"d":"12-09"}, {"x":1}, {"d":20261209}]'));
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-09"}, {"d":"2026-12-09","local_newer":true}, {"d":"2026-12-09","local_newer":"true"}]'));
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-10"}, {"d":"2026-12-11"}, {"d":"2025-12-09"}]'));
select t.r(:'u');
SQL

run "S25b the oldest accepted day is today - 365 exactly; today - 366 is dropped" "ok v[12-08=spent] sp[12-08] rf[] f[c];ok v[] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 1, '{}', '2025-01-06');
select t.sum(t.s(:'u', '2026-12-08 12:00:00+05:30', '[{"d":"2025-12-08"}]'));
select t.sum(t.s(:'u', '2026-12-08 12:00:00+05:30', '[{"d":"2025-12-07"}]'));
SQL

run "S25c local_newer as the STRING \"true\" is not the flag (only a JSON true is)" "ok v[12-09=spent] sp[12-09] rf[] f[]" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-09","local_newer":"true"}]'));
SQL

run "S37a 60 candidates accepted" "60" <<'SQL'
select t.up(:'u', 0, '{}', '2026-12-07');
select jsonb_array_length(t.s(:'u', :'thu', (select jsonb_agg(jsonb_build_object('d', to_char(date '2026-12-09' - g, 'YYYY-MM-DD'))) from generate_series(0, 59) g)) -> 'verdicts');
SQL

run "S37b 61 candidates refused, nothing written" "ERROR:  settle_streak_freezes: at most 60 candidates" <<'SQL'
select t.up(:'u', 0, '{}', '2026-12-07');
select t.s(:'u', :'thu', (select jsonb_agg(jsonb_build_object('d', to_char(date '2026-12-09' - g, 'YYYY-MM-DD'))) from generate_series(0, 60) g));
SQL

run "S26 the credit prunes plain dates and markers older than 365 days" "ok v[] sp[] rf[] f[c];1|2025-12-10,refund:2025-12-10,2026-12-01|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{2025-11-01,refund:2025-11-01,2025-12-09,2025-12-10,refund:2025-12-10,2026-12-01}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S27 no row: inserted with the defaults, then settled" "ok v[12-09=spent] sp[12-09] rf[] f[c];1|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
SQL

run "S27b a call that changes nothing still takes ownership once, then leaves the version alone" "ok v[] sp[] rf[] f[];1||2026-12-07|f|-|t|6;ok v[] sp[] rf[] f[];1||2026-12-07|f|-|t|6" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
update public.user_progress set streak_progress_version = 5 where user_id = :'u';
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S29 completions are unique per (user, scheduled_date)" "1" <<'SQL'
select count(*) from pg_constraint c
 where c.conrelid = 'public.workout_schedule_completions'::regclass and c.contype = 'u'
   and (select array_agg(a.attname::text order by a.attname::text) from pg_attribute a
         where a.attrelid = c.conrelid and a.attnum = any (c.conkey)) = array['scheduled_date', 'user_id'];
SQL

# ---------------------------------------------------------------- cloud day evidence
run "S31a no cloud evidence, local not newer: a MISS (never not_workout)" "t;ok v[12-09=spent,12-03=spent] sp[12-09,12-03] rf[] f[];ok v[11-25=spent] sp[11-25] rf[] f[]" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-14', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
-- 12-09: the week row is over the size bound.
select t.day(:'u', '2026-12-09', '{"type":"rest"}');
update public.user_schedule_weeks set days = days || jsonb_build_object('pad',
         (select string_agg(md5(random()::text || g::text), '') from generate_series(1, 30000) g))
 where user_id = :'u' and week_start = '2026-12-07';
select pg_column_size(days) > 262144 from public.user_schedule_weeks where user_id = :'u' and week_start = '2026-12-07';
-- 12-03: the day value is not an object.  11-25: the week is not listed in the manifest.
select t.day(:'u', '2026-12-03', '"rest"');
select t.day(:'u', '2026-11-25', '{"type":"rest"}', false);
select t.sum(t.s(:'u', '2026-12-10 12:00:00+05:30', t.c('12-09,12-03')));
select t.sum(t.s(:'u', '2026-12-10 12:00:00+05:30', t.c('11-25')));
SQL

run "S31b days not an object; manifest not an array: a MISS" "ok v[12-09=spent] sp[12-09] rf[] f[];ok v[12-09=covered,12-02=spent] sp[12-02] rf[] f[]" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-14', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.day(:'u', '2026-12-09', '{"type":"rest"}');
select t.day(:'u', '2026-12-02', '{"type":"rest"}');
update public.user_schedule_weeks set days = jsonb_build_array(days) where user_id = :'u' and week_start = '2026-12-07';
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
update public.user_workout_plan set weeks = jsonb_build_object('w', weeks) where user_id = :'u';
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-02')));
SQL

run "S31c no cloud evidence, local newer: unknown" "ok v[11-25=unknown] sp[] rf[] f[];ok v[12-03=unknown] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-14', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-06-01');
select t.day(:'u', '2026-11-25', '{"type":"rest"}', false);
select t.day(:'u', '2026-12-03', '"rest"');
select t.sum(t.s(:'u', :'thu', t.c('11-25!')));
select t.sum(t.s(:'u', :'thu', t.c('12-03!')));
SQL

run "S31d no refund from a day row that is not evidence (unlisted week)" "ok v[] sp[] rf[] f[]" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'rest', 'arranged_at_ms', t.ms('2026-12-08 09:00:00+05:30')), false);
select t.sum(t.s(:'u', :'thu', '[]'));
SQL

run "S35 cloud day status completed with no completions row: completed, entry from the day row" "ok v[12-09=completed] sp[] rf[] f[];2026-12-09|2026-12-09T07:00:00.000Z|Legs + Core" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', jsonb_build_object('type', 'workout', 'status', 'completed', 'workout_name', 'Legs + Core',
                                                    'completed_at_ms', t.ms('2026-12-09 12:30:00+05:30')));
select t.s(:'u', :'thu', t.c('12-09')) as j \gset
select t.sum(:'j');
select ((:'j')::jsonb #>> '{completions,0,scheduled_date}') || '|' || ((:'j')::jsonb #>> '{completions,0,completed_at}')
       || '|' || ((:'j')::jsonb #>> '{completions,0,workout_name}');
SQL

# ---------------------------------------------------------------- pass order
run "S32 no credit due, stock 1, two misses: the NEWER is spent" "ok v[12-09=spent,12-08=no_stock] sp[12-09] rf[] f[];0|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-08,12-09')));
select t.r(:'u');
SQL

run "S39 null stamp, two misses this week, stock 1: newer in pass 1, credit, older in pass 2" "ok v[12-09=spent,12-08=spent] sp[12-09,12-08] rf[] f[c];0|2026-12-09,2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', null);
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-08')));
select t.r(:'u');
SQL

run "S40 pass 1 ends no_stock last week; the credit still pays this week's miss" "ok v[12-08=spent,12-03=no_stock] sp[12-08] rf[] f[c];0|2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', t.c('12-08,12-03')));
select t.r(:'u');
SQL

run "S40b last week's miss takes the old stock, this week's takes the credit" "ok v[12-08=spent,12-03=spent] sp[12-03,12-08] rf[] f[c];0|2026-12-03,2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', t.c('12-08,12-03')));
select t.r(:'u');
SQL

# ---------------------------------------------------------------- B-pass additions (PR 501)
run "S42a a day row's arranged_at_ms out of range (huge, negative) is no stamp: no raise, no refund" "ok v[] sp[] rf[] f[];0|2026-12-08,2026-12-05|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08,2026-12-05}', '2026-12-07');
select t.day(:'u', '2026-12-08', '{"type":"rest","arranged_at_ms":1e30}');
select t.day(:'u', '2026-12-05', '{"type":"rest","arranged_at_ms":-5}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S42b a day row's completed_at_ms out of range: completed, the completion carries no time, no raise" "ok v[12-09=completed] sp[] rf[] f[];null" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', '{"type":"workout","status":"completed","completed_at_ms":1e30}');
select t.s(:'u', :'thu', t.c('12-09')) as j \gset
select t.sum(:'j'::jsonb);
select coalesce((:'j'::jsonb) -> 'completions' -> 0 ->> 'completed_at', 'null');
SQL

run "S42c a day row's completed_at_ms in range is carried" "2026-12-09T05:00:00.000Z" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.day(:'u', '2026-12-09', jsonb_build_object('type', 'workout', 'status', 'completed', 'completed_at_ms', t.ms('2026-12-09 10:30:00+05:30')));
select t.s(:'u', :'thu', t.c('12-09')) -> 'completions' -> 0 ->> 'completed_at';
SQL

run "S43a lapse: a refunded row with a year left does not hold the clamp back" "ok v[] sp[] rf[] f[k];1||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'refunded', '2027-11-01', '2026-01-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S43b lapse: a cancelled row with time left does not hold the clamp back" "ok v[] sp[] rf[] f[k];1||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'cancelled', '2027-01-01', '2026-01-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S43c lapse: an active row that ended 10 hours ago holds it back (renewal lag)" "ok v[] sp[] rf[] f[];3||2026-12-07|t|-|t|1" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', true);
select t.sub(:'u', 'active', (:'thu')::timestamptz - interval '10 hours', '2026-10-01');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S44a a second call that changes ONLY the stamp is written (PRO at the cap, new week)" "3||2026-11-30|t|-|t|1;3||2026-12-07|t|-|t|2" <<'SQL'
select t.up(:'u', 3, '{}', '2026-11-30', true);
select t.sub(:'u', 'active', '2027-01-01', '2026-01-01');
select t.s(:'u', '2026-12-06 12:00:00+05:30', '[]') ->> 'nothing';
select t.r(:'u');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.r(:'u');
SQL

run "S44b a second call that changes ONLY the grant flag is written" "3||2026-12-07|f|-|t|1;ok v[] sp[] rf[] f[g];3||2026-12-07|t|-|t|2" <<'SQL'
select t.up(:'u', 3, '{}', '2026-12-07', false);
select t.sub(:'u', 'expired', (:'thu')::timestamptz - interval '10 hours', '2026-10-01');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.r(:'u');
select t.sub(:'u', 'active', '2027-01-01', '2026-12-10 11:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S44c a second call that changes ONLY the gap date is written" "0||2026-12-07|f|-|t|1;0||2026-12-07|f|2026-12-08|t|2" <<'SQL'
select t.up(:'u', 0, '{}', '2026-12-07');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.r(:'u');
select t.s(:'u', :'thu', '[]', '2026-12-08') ->> 'nothing';
select t.r(:'u');
SQL

run "S44d a second call that changes ONLY the ledger (an owed refund at stock 0 is a stock change too; a marker with it)" "1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|2" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.r(:'u');
SQL

run "S44e a second call that changes ONLY the ledger (a refund and a spend in one call: the stock ends where it began)" "0|2026-12-08|2026-12-07|f|-|t|1;ok v[12-09=spent] sp[12-09] rf[12-08] f[];0|2026-12-08,refund:2026-12-08,2026-12-09|2026-12-07|f|-|t|2" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
select t.r(:'u');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
SQL

run "S45a gap bounds: today is accepted, today - 365 is accepted, today - 366 is not" "ok v[] sp[] rf[] f[z];0||2026-12-07|f|2026-12-10|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-10'));
select t.r(:'u');
SQL

run "S45b gap bounds: today - 365 is recorded, today - 366 is ignored" "1||2026-12-07|f|-|t|1;1||2026-12-07|f|2025-12-10|t|2" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.s(:'u', :'thu', '[]', '2025-12-09') ->> 'nothing';
select t.r(:'u');
select t.s(:'u', :'thu', '[]', '2025-12-10') ->> 'nothing';
select t.r(:'u');
SQL

run "S45c a credit stamped on the gap's own Monday does not survive the reset; one stamped after it does" "ok v[] sp[] rf[] f[z];0||2026-12-07|f|2026-12-07|t|1;ok v[] sp[] rf[] f[];1||2026-12-07|f|2026-12-06|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', '[]', '2026-12-07'));
select t.r(:'u');
select gen_random_uuid() as u2 \gset
select t.up(:'u2', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u2', :'thu', '[]', '2026-12-06'));
select t.r(:'u2');
SQL

run "S46a refund: type off, and status dropped, each stamped before the day ended" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1;ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u', '2026-12-08', jsonb_build_object('type', 'off', 'arranged_at_ms', t.ms('2026-12-08 09:00:00+05:30')));
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select gen_random_uuid() as u2 \gset
select t.up(:'u2', 0, '{2026-12-08}', '2026-12-07');
select t.day(:'u2', '2026-12-08', jsonb_build_object('type', 'workout', 'status', 'dropped', 'arranged_at_ms', t.ms('2026-12-08 09:00:00+05:30')));
select t.sum(t.s(:'u2', :'thu', '[]'));
select t.r(:'u2');
SQL

run "S46b two refunds owed, room for one: the OLDER date is paid" "ok v[] sp[] rf[12-08] f[];1|2026-12-09,2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-09,2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.done(:'u', '2026-12-09', '2026-12-09 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "S46c pass 2 labels: the credit pays the newest, then no_stock, then beyond_break" "ok v[12-09=spent,12-08=no_stock,12-07=beyond_break] sp[12-09] rf[] f[c]" <<'SQL'
select t.up(:'u', 0, '{}', null);
select t.sum(t.s(:'u', :'thu', t.c('12-09,12-08,12-07')));
SQL

# ---------------------------------------------------------------- a device whose restore has not settled (delta review)
run "S47a history not ready: no day is judged and no credit is given; the ready call then settles last week FIRST, then credits" "ok v[] sp[] rf[] f[];1||2026-11-30|f|-|t|1;ok v[12-05=spent] sp[12-05] rf[] f[c];1|2026-12-05|2026-12-07|f|-|t|2" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', t.c('12-05'), null, null, false));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', t.c('12-05')));
select t.r(:'u');
SQL

run "S47b history not ready: the first-PRO grant is still given (and the week is not stamped)" "ok v[] sp[] rf[] f[g];3||2026-11-30|t|-|t|1" <<'SQL'
select t.up(:'u', 0, '{}', '2026-11-30', false);
select t.sub(:'u', 'active', '2027-01-01', '2026-12-01');
select t.sum(t.s(:'u', :'thu', t.c('12-05'), null, null, false));
select t.r(:'u');
SQL

run "S47c history not ready: a refund, the lapse clamp and the gap reset still happen" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1;ok v[] sp[] rf[] f[k];1||2026-12-07|t|-|t|1;ok v[] sp[] rf[] f[z];0||2026-12-07|f|2026-12-08|t|1" <<'SQL'
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]', null, null, false));
select t.r(:'u');
select gen_random_uuid() as u2 \gset
select t.up(:'u2', 3, '{}', '2026-12-07', true);
select t.sum(t.s(:'u2', :'thu', '[]', null, null, false));
select t.r(:'u2');
select gen_random_uuid() as u3 \gset
select t.up(:'u3', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u3', :'thu', '[]', '2026-12-08', null, false));
select t.r(:'u3');
SQL

run "S47d a NULL flag is ready (an older caller): the day is judged" "ok v[12-09=spent] sp[12-09] rf[] f[]" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.sum(t.s(:'u', :'thu', t.c('12-09'), null, null, null));
SQL

# ---------------------------------------------------------------- switch
run "S23 switch off: disabled, nothing read or written, no row inserted" "disabled;1||2026-11-30|f|-|f|0;disabled;NO ROW" <<'SQL'
begin;
update public.streak_settle_config set enabled = false;
select t.up(:'u', 1, '{}', '2026-11-30');
select t.sum(t.s(:'u', :'thu', t.c('12-09')));
select t.r(:'u');
select gen_random_uuid() as fresh \gset
select t.sum(t.s(:'fresh', :'thu', t.c('12-09')));
select t.r(:'fresh');
rollback;
SQL

# ---------------------------------------------------------------- the old RPC
run "S22a update_streak_progress on an owned row with the switch on: NULL, row unchanged" "NULL;0|2026-12-09|2026-12-07|f|-|t|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.s(:'u', :'thu', t.c('12-09')) ->> 'nothing';
select coalesce(public.update_streak_progress(:'u', 1, 3, '{}', '2026-12-14')::text, 'NULL');
select t.r(:'u');
SQL

run "S22b not owned: the old behaviour (update with the version, NULL on a stale version)" "1;NULL;3|2026-12-01|2026-12-07|f|-|f|1" <<'SQL'
select t.up(:'u', 1, '{}', '2026-11-30');
select coalesce(public.update_streak_progress(:'u', 0, 3, '{2026-12-01}', '2026-12-07')::text, 'NULL');
select coalesce(public.update_streak_progress(:'u', 0, 0, '{}', '2026-12-14')::text, 'NULL');
select t.r(:'u');
SQL

run "S22c owned with the switch off: the old behaviour" "2;2|2026-12-01|2026-12-07|f|-|t|2" <<'SQL'
select t.up(:'u', 1, '{}', '2026-12-07');
select t.s(:'u', :'thu', '[]') ->> 'nothing';
begin;
update public.streak_settle_config set enabled = false;
select coalesce(public.update_streak_progress(:'u', 1, 2, '{2026-12-01}', null)::text, 'NULL');
select t.r(:'u');
rollback;
SQL

run "S38a update_streak_progress: no row + expected 0 inserts; expected 3 does not" "NULL;NO ROW;1;2||2026-12-07|f|-|f|1" <<'SQL'
select coalesce(public.update_streak_progress(:'u', 3, 2, '{}', '2026-12-07')::text, 'NULL');
select t.r(:'u');
select coalesce(public.update_streak_progress(:'u', 0, 2, null, '2026-12-07')::text, 'NULL');
select t.r(:'u');
SQL

check "S38b update_streak_progress: SECURITY DEFINER, search_path and ACL equal before and after" "t" \
  "$(pg -t -A -c "select (p.prosecdef, p.proconfig::text, p.proacl::text) is not distinct from (select (x.prosecdef, x.proconfig, x.proacl) from t.pins x) and p.prosecdef from pg_proc p where p.oid = 'public.update_streak_progress(uuid,bigint,integer,text[],text)'::regprocedure")"

# ---------------------------------------------------------------- the door (S21)
as_user() { # $1 role, $2 sub ('' for none), $3 sql
  local claims='{}'
  [ -n "$2" ] && claims="{\"sub\":\"$2\",\"role\":\"$1\"}"
  pg -t -A <<SQL
BEGIN;
SET LOCAL ROLE $1;
SELECT set_config('request.jwt.claims', '$claims', true);
SELECT set_config('request.jwt.claim.sub', '${2}', true);
$3
COMMIT;
SQL
}
UA='aaaaaaaa-0000-4000-8000-00000000000a'
UB='bbbbbbbb-0000-4000-8000-00000000000b'
pg -c "select t.up('$UA', 1, '{}', null), t.up('$UB', 1, '{}', null)" >/dev/null
TODAY=$(pg -t -A -c "select to_char((now() at time zone 'Asia/Kolkata')::date, 'YYYY-MM-DD')")
YDAY=$(pg -t -A -c "select to_char((now() at time zone 'Asia/Kolkata')::date - 1, 'YYYY-MM-DD')")

out=$(as_user authenticated "$UA" "SELECT (public.settle_streak_freezes('$TODAY', '[{\"d\":\"$YDAY\"}]')) #>> '{verdicts,0,verdict}';" 2>&1 | grep -v '^$' | tail -1)
check "S21a the wrapper settles the CALLER's row with the real clock" "spent" "$out"
check "S21b ... and only the caller's row" "t|f" "$(pg -t -A -c "select (select streak_freezes_server_owned from public.user_progress where user_id='$UA') || '|' || (select streak_freezes_server_owned from public.user_progress where user_id='$UB')" | sed 's/true/t/;s/false/f/')"
out=$(as_user authenticated "$UA" "SELECT jsonb_array_length((public.settle_streak_freezes('$TODAY', '[{\"d\":\"$YDAY\"}]', null, false)) -> 'verdicts');" 2>&1 | grep -v '^$' | tail -1)
check "S21k the wrapper passes the history flag through: not ready, the candidate is not judged" "0" "$out"
out=$(as_user authenticated "" "SELECT public.settle_streak_freezes('$TODAY', '[]');" 2>&1 | grep -c 'no authenticated user')
check "S21c authenticated with no subject: exception" "1" "$out"
out=$(as_user anon "" "SELECT public.settle_streak_freezes('$TODAY', '[]');" 2>&1 | grep -c 'permission denied for function settle_streak_freezes')
check "S21d anon cannot execute the wrapper" "1" "$out"
out=$(as_user service_role "" "SELECT public.settle_streak_freezes('$TODAY', '[]');" 2>&1 | grep -c 'no authenticated user')
check "S21e service role with no subject: exception" "1" "$out"
out=$(as_user authenticated "$UA" "SELECT public._settle_streak_freezes_at('$UB', now(), '$TODAY', '[]', null);" 2>&1 | grep -c 'permission denied for function _settle_streak_freezes_at')
check "S21f a user cannot call the inner function (no spoofed user or clock)" "1" "$out"
check "S21g ACL: only the wrapper is executable, and only by authenticated (+ owner roles)" "f|f|f|f|f|f|f|t" "$(pg -t -A -c "select concat_ws('|',
  has_function_privilege('anon','public._settle_streak_freezes_at(uuid,timestamptz,date,jsonb,date,boolean)','execute'),
  has_function_privilege('authenticated','public._settle_streak_freezes_at(uuid,timestamptz,date,jsonb,date,boolean)','execute'),
  has_function_privilege('anon','public._streak_cloud_day(uuid,date)','execute'),
  has_function_privilege('authenticated','public._streak_cloud_day(uuid,date)','execute'),
  has_function_privilege('anon','public._streak_try_date(text)','execute'),
  has_function_privilege('authenticated','public._streak_try_date(text)','execute'),
  has_function_privilege('anon','public.settle_streak_freezes(date,jsonb,date,boolean)','execute'),
  has_function_privilege('authenticated','public.settle_streak_freezes(date,jsonb,date,boolean)','execute'))" | sed 's/true/t/g;s/false/f/g')"
out=$(as_user authenticated "$UA" "SELECT count(*) FROM public.streak_settle_config;" 2>&1 | grep -c 'permission denied for table streak_settle_config')
check "S21h the switch table is not readable by a user" "1" "$out"
out=$(as_user authenticated "$UA" "SELECT coalesce(public.update_streak_progress('$UB', 0, 3, '{}', null)::text, 'NULL');" 2>&1 | grep -c 'cross-account streak write blocked')
check "S21i update_streak_progress still blocks a cross-account write" "1" "$out"
check "S21j every new function is SECURITY DEFINER with an empty search_path (the pure date helper: search_path only)" '_settle_streak_freezes_at:t:{"search_path=\"\""},_streak_cloud_day:t:{"search_path=\"\""},_streak_try_date:f:{"search_path=\"\""},settle_streak_freezes:t:{"search_path=\"\""}' \
  "$(pg -t -A -c "select string_agg(p.proname || ':' || case when p.prosecdef then 't' else 'f' end || ':' || p.proconfig::text, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname in ('settle_streak_freezes','_settle_streak_freezes_at','_streak_cloud_day','_streak_try_date')")"

# ---------------------------------------------------------------- two sessions (S24)
UC=$(pg -t -A -c "select gen_random_uuid()")
pg -c "select t.up('$UC', 0, '{}', '2026-11-30')" >/dev/null
(
  pg -t -A >/dev/null 2>&1 <<SQL
BEGIN;
SELECT t.s('$UC', '2026-12-10 12:00:00+05:30', t.c('12-09'));
SELECT pg_sleep(3);
COMMIT;
SQL
) &
held=0
for _ in $(seq 1 50); do
  held=$(pg -t -A -c "select count(*) from pg_stat_activity where state = 'active' and query like '%pg_sleep(3)%' and pid <> pg_backend_pid()")
  [ "$held" -ge 1 ] && break
  sleep 0.1
done
check "S24 (setup) the first session holds its transaction open" "1" "$held"
out=$(pg -t -A -c "select t.sum(t.s('$UC', '2026-12-10 12:00:00+05:30', t.c('12-08')))")
wait
check "S24a the second session waits and sees the first one's credit and debit" "ok v[12-08=no_stock] sp[] rf[] f[]" "$out"
check "S24b one credit, one debit" "0|2026-12-09|2026-12-07|f|-|t|1" "$(pg -t -A -c "select t.r('$UC')")"

# S24c/d: the first session is still INSIDE the function (it read the row and has not written yet: a
# BEFORE UPDATE trigger that sleeps only for a session that asked for it) when the second one starts.
# Only the row lock taken at the read makes the second session wait here.
pg <<'SQL' >/dev/null || { echo "S24 trigger fixture failed"; exit 2; }
CREATE FUNCTION t.slow_update() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF coalesce(current_setting('t.slow_s', true), '') <> '' THEN
    PERFORM pg_sleep(current_setting('t.slow_s', true)::float8);
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER t_slow_update BEFORE UPDATE ON public.user_progress FOR EACH ROW EXECUTE FUNCTION t.slow_update();
SQL
UD=$(pg -t -A -c "select gen_random_uuid()")
pg -c "select t.up('$UD', 0, '{}', '2026-11-30')" >/dev/null
(
  pg -t -A >/dev/null 2>&1 <<SQL
SET t.slow_s = '3';
SELECT /* S24LOCK */ t.s('$UD', '2026-12-10 12:00:00+05:30', t.c('12-09'));
SQL
) &
held=0
for _ in $(seq 1 50); do
  held=$(pg -t -A -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%S24LOCK%' and pid <> pg_backend_pid()")
  [ "$held" -ge 1 ] && break
  sleep 0.1
done
check "S24 (setup) the first session is inside the function, before its write" "1" "$held"
out=$(pg -t -A -c "select t.sum(t.s('$UD', '2026-12-10 12:00:00+05:30', t.c('12-08')))")
wait
check "S24c the second session waits for the row lock taken at the read" "ok v[12-08=no_stock] sp[] rf[] f[]" "$out"
check "S24d one credit, one debit" "0|2026-12-09|2026-12-07|f|-|t|1" "$(pg -t -A -c "select t.r('$UD')")"

check "S27c no row ever left the 0..3 range or lost ownership bookkeeping" "0" \
  "$(pg -t -A -c "select count(*) from public.user_progress where streak_freezes_available not between 0 and 3")"

# ── R: the refund replay. Clock: Thursday 2026-12-10 (this Monday 12-07, last week 11-30..12-06). ──
W='{"type":"workout","status":"planned"}'
run "R1 the founder's shape: a spend from September is final, this week's wrong spend comes back" "ok v[] sp[] rf[12-08] f[];1|2026-09-16,2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-09-16,2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-09-16', '2026-09-16 10:00:00+05:30');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.day(:'u', '2026-12-02', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R2 last week's wrong spend, nothing missed after it (dropped, completed, rest, moved, off): refunded" "ok v[] sp[] rf[12-01] f[];1|2026-12-01,refund:2026-12-01|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-01}', '2026-12-07');
select t.done(:'u', '2026-12-01', '2026-12-01 10:00:00+05:30');
select t.day(:'u', '2026-12-02', '{"type":"workout","status":"dropped"}');
select t.day(:'u', '2026-12-03', '{"type":"workout","status":"completed"}');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"planned"}');
select t.day(:'u', '2026-12-05', '{"type":"workout","status":"moved"}');
select t.day(:'u', '2026-12-06', '{"type":"off","status":"planned"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

for X in 2026-12-03 2026-12-04 2026-12-06; do
run "R3 a workout missed without cover on $X, after the spend: no refund, no marker" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '$X', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL
done

run "R4 the later missed day is covered by its own freeze: refunded" "ok v[] sp[] rf[12-02] f[];1|2026-12-02,2026-12-04,refund:2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02,2026-12-04}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R5 the later planned day has a completion row (the row was not updated): refunded" "ok v[] sp[] rf[12-02] f[];1|2026-12-02,refund:2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.done(:'u', '2026-12-04', '2026-12-09 21:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R6 a day with no row, a non-object day and a workout row with status rest are not misses: refunded" "ok v[] sp[] rf[12-02] f[];1|2026-12-02,refund:2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '"not an object"');
select t.day(:'u', '2026-12-05', '{"type":"workout","status":"rest"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R7 a day object with no type and no status is a workout day: a miss, no refund" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"workout_name":"Legs"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R8 a missed day ON the spend's day or before it does not block" "ok v[] sp[] rf[12-03] f[];1|2026-12-03,refund:2026-12-03|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-03}', '2026-12-07');
select t.done(:'u', '2026-12-03', '2026-12-03 10:00:00+05:30');
select t.day(:'u', '2026-12-02', '$W');
select t.day(:'u', '2026-12-03', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R9 last week is not listed in the manifest: no refund yet; once listed, refunded" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1;ok v[] sp[] rf[12-02] f[];1|2026-12-02,refund:2026-12-02|2026-12-07|f|-|t|2" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}', false);
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
select t.day(:'u', '2026-12-05', '{"type":"rest","status":"rest"}', true);
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R10 no week row at all for last week: no refund, no error" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R11 a manifest that is not an array: no refund, no error" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}');
update public.user_workout_plan set weeks = '{"2026-11-30": true}'::jsonb where user_id = :'u';
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R11b a week row whose days are not an object: no refund, no error" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}');
update public.user_schedule_weeks set days = '[]'::jsonb where user_id = :'u';
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R12 last Sunday's spend (made at 00:00 on Monday): refunded with no week row needed" "ok v[] sp[] rf[12-06] f[];1|2026-12-06,refund:2026-12-06|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-06}', '2026-12-07');
select t.done(:'u', '2026-12-06', '2026-12-06 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R13 the age bound: last week's Monday is still open, the Sunday before it is final" "ok v[] sp[] rf[11-30] f[];1|2026-11-29,2026-11-30,refund:2026-11-30|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-11-29,2026-11-30}', '2026-12-07');
select t.done(:'u', '2026-11-29', '2026-11-29 10:00:00+05:30');
select t.done(:'u', '2026-11-30', '2026-11-30 10:00:00+05:30');
select t.day(:'u', '2026-12-01', '{"type":"rest","status":"rest"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R14 a miss of THIS week does not block the refund and takes the refunded freeze in the same call" "ok v[12-09=spent] sp[12-09] rf[12-08] f[];0|2026-12-08,refund:2026-12-08,2026-12-09|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.day(:'u', '2026-12-09', '$W');
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-09"}]'));
select t.r(:'u');
SQL

run "R15 not ready: the refund is paid and no day judged; the next ready call spends it on this week's miss" "ok v[] sp[] rf[12-08] f[];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1;ok v[12-09=spent] sp[12-09] rf[] f[];0|2026-12-08,refund:2026-12-08,2026-12-09|2026-12-07|f|-|t|2" <<SQL
select t.up(:'u', 0, '{2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.day(:'u', '2026-12-09', '$W');
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-09"}]', null, null, false));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', '[{"d":"2026-12-09"}]'));
select t.r(:'u');
SQL

run "R16 two owed dates: the first is blocked by a later miss, the second (after that miss) is judged on its own" "ok v[] sp[] rf[12-05] f[];1|2026-12-01,2026-12-05,refund:2026-12-05|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-01,2026-12-05}', '2026-12-07');
select t.done(:'u', '2026-12-01', '2026-12-01 10:00:00+05:30');
select t.done(:'u', '2026-12-05', '2026-12-05 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R17 the cap is full: an owed refund stays owed, no marker" "ok v[] sp[] rf[] f[];1|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 1, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R18 an unreadable last week blocks only its own date: this week's owed date after it in the ledger is still refunded" "ok v[] sp[] rf[12-08] f[];1|2026-12-02,2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02,2026-12-08}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

# Code review of PR 508 (seat A, P1): a missed day of last week that THIS call judges and can fund.
run "R19 the later miss is a candidate of this call (stamp last Monday): refunded, and the freeze covers that miss" "ok v[12-04=spent] sp[12-04] rf[12-02] f[c];1|2026-12-02,refund:2026-12-02,2026-12-04|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-11-30');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-04')));
select t.r(:'u');
SQL

run "R20 the later miss is a candidate but behind the stamp (unfundable): it still blocks" "ok v[12-04=unfundable] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-04')));
select t.r(:'u');
SQL

run "R21 not ready: the candidate is not judged, so it blocks; the next ready call refunds and covers it" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-11-30|f|-|t|1;ok v[12-04=spent] sp[12-04] rf[12-02] f[c];1|2026-12-02,refund:2026-12-02,2026-12-04|2026-12-07|f|-|t|2" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-11-30');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-04'), null, null, false));
select t.r(:'u');
select t.sum(t.s(:'u', :'thu', t.c('12-04')));
select t.r(:'u');
SQL

run "R22 two later misses, one a candidate and one not: the one nobody judges still blocks" "ok v[12-04=no_stock] sp[] rf[] f[c];1|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-11-30');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.day(:'u', '2026-12-05', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-04')));
select t.r(:'u');
SQL

run "R23 a spend on last Saturday with a missed Sunday after it: no refund" "ok v[] sp[] rf[] f[];0|2026-12-05|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-05}', '2026-12-07');
select t.done(:'u', '2026-12-05', '2026-12-05 10:00:00+05:30');
select t.day(:'u', '2026-12-06', '$W');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R24 last week's row is over the size bound: unreadable, no refund" "t;ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}');
update public.user_schedule_weeks set days = days || jsonb_build_object('pad',
         (select string_agg(md5(random()::text || g::text), '') from generate_series(1, 30000) g))
 where user_id = :'u' and week_start = '2026-11-30';
select pg_column_size(days) > 262144 from public.user_schedule_weeks where user_id = :'u' and week_start = '2026-11-30';
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R25 the manifest is over the size bound: unreadable, no refund" "t;ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '{"type":"rest","status":"rest"}');
update public.user_workout_plan set weeks = weeks || (select jsonb_agg(md5(random()::text || g::text)) from generate_series(1, 8000) g)
 where user_id = :'u';
select pg_column_size(weeks) > 65536 from public.user_workout_plan where user_id = :'u';
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R26 only the week BEFORE last is listed and clean: last week is unreadable, no refund" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-11-25', '{"type":"rest","status":"rest"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

# Code review of PR 508 (seat D): cases that pass for one reason only.
run "R27 the age bound alone: last week is readable and clean, the September spend still stays" "ok v[] sp[] rf[] f[];0|2026-09-16|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-09-16}', '2026-12-07');
select t.done(:'u', '2026-09-16', '2026-09-16 10:00:00+05:30');
select t.day(:'u', '2026-12-02', '{"type":"rest","status":"rest"}');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R28 a free user, a refund and the weekly credit in one call: the cap of 1 holds" "ok v[] sp[] rf[12-08] f[c];1|2026-12-08,refund:2026-12-08|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-08}', '2026-11-30');
select t.done(:'u', '2026-12-08', '2026-12-08 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

run "R29 ANOTHER user's completion on the missed day does not cover it: no refund" "ok v[] sp[] rf[] f[];0|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-07');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.done(gen_random_uuid(), '2026-12-04', '2026-12-04 10:00:00+05:30');
select t.sum(t.s(:'u', :'thu', '[]'));
select t.r(:'u');
SQL

# Deep review of PR 508 (seat G): what a real device sends.
run "R30 two later misses, BOTH candidates: refunded; the newest takes the freeze, the older one has no stock" "ok v[12-05=spent,12-04=no_stock] sp[12-05] rf[12-02] f[c];1|2026-12-02,refund:2026-12-02,2026-12-05|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-11-30');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.day(:'u', '2026-12-05', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-05,12-04')));
select t.r(:'u');
SQL

run "R31 the device sends only the NEWEST miss (its walk stopped there); the older miss nobody judges blocks" "ok v[12-05=no_stock] sp[] rf[] f[c];1|2026-12-02|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-11-30');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.day(:'u', '2026-12-05', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-05')));
select t.r(:'u');
SQL

# Deep review of PR 508 (seat E): the edges of "behind the stamp".
run "R32 the candidate miss is ON the stamp date (not behind it): refunded and covered" "ok v[12-03=spent] sp[12-03] rf[12-02] f[c];1|2026-12-02,refund:2026-12-02,2026-12-03|2026-12-07|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-03');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-03', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-03')));
select t.r(:'u');
SQL

run "R33 a stamp in the future sets no horizon: the candidate miss does not block" "ok v[12-04=spent] sp[12-04] rf[12-02] f[];0|2026-12-02,refund:2026-12-02,2026-12-04|2026-12-14|f|-|t|1" <<SQL
select t.up(:'u', 0, '{2026-12-02}', '2026-12-14');
select t.done(:'u', '2026-12-02', '2026-12-02 10:00:00+05:30');
select t.day(:'u', '2026-12-04', '$W');
select t.sum(t.s(:'u', :'thu', t.c('12-04')));
select t.r(:'u');
SQL

# ── G: the direct-write guard (the migration *_streak_freeze_guard.sql, else its draft) ──
GSQL_DEFAULT="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_streak_freeze_guard.sql 2>/dev/null | head -1)"
[ -n "$GSQL_DEFAULT" ] || GSQL_DEFAULT="$HERE/streak_freeze_guard_draft.sql"
GSQL="${GSQL:-$GSQL_DEFAULT}"
[ -f "$GSQL" ] || { echo "MISSING FILE: $GSQL"; exit 2; }
echo "rehearsing: $GSQL"
# The live table's door: the owner's own-row policy and the table grant.
pg <<'SQL' || { echo "guard fixture failed"; exit 2; }
CREATE POLICY user_progress_own ON public.user_progress FOR ALL
  USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_progress TO authenticated, service_role;
SQL
grow() { pg -t -A -c "select concat_ws('|', streak_freezes_available, array_to_string(streak_freezes_used_dates, ','), coalesce(streak_freezes_last_refill::text, '-'), streak_freezes_first_pro_grant_done, coalesce(streak_freezes_last_gap_reset::text, '-'), streak_freezes_server_owned, streak_progress_version, coalesce(current_streak_days::text, '-')) from public.user_progress where user_id='$1'" | sed 's/|true/|t/g;s/|false/|f/g'; }
UG='aaaaaaaa-0000-4000-8000-0000000000e1'
UH='aaaaaaaa-0000-4000-8000-0000000000e2'
ATTACK="UPDATE public.user_progress SET streak_freezes_available = 3, streak_freezes_used_dates = ARRAY['1999-01-01'], streak_freezes_last_refill = '2020-01-06', streak_freezes_first_pro_grant_done = true, streak_freezes_server_owned = NOT streak_freezes_server_owned, streak_freezes_last_gap_reset = '2020-01-01', current_streak_days = 7 WHERE user_id ="
# Without the guard the door is open (the cases below are not vacuous).
as_user authenticated "$UG" "SELECT public.settle_streak_freezes('$TODAY', '[]');" >/dev/null 2>&1
G0="$(grow "$UG")"
as_user authenticated "$UG" "$ATTACK '$UG';" >/dev/null 2>&1
check "G0 control: WITHOUT the guard a direct write changes an owned row's freezes and ownership" "3|1999-01-01|2020-01-06|t|2020-01-01|f" "$(grow "$UG" | cut -d'|' -f1-6)"
pg -c "DELETE FROM public.user_progress WHERE user_id='$UG'" >/dev/null

pg -f - < "$GSQL" >/dev/null 2>&1 || { echo "FAIL the guard file does not apply"; FAILS=$((FAILS + 1)); }
out=$(pg -f - < "$GSQL" 2>&1 | grep -c -i 'error')
check "G1 the guard file applies twice" "0" "$out"

as_user authenticated "$UG" "SELECT public.settle_streak_freezes('$TODAY', '[]');" >/dev/null 2>&1
check "G2 (setup) the row is server-owned" "$G0" "$(grow "$UG")"
as_user authenticated "$UG" "$ATTACK '$UG';" >/dev/null 2>&1
check "G3 a direct write to an owned row keeps every freeze column and the ownership; another column still lands" "$(echo "$G0" | cut -d'|' -f1-7)|7" "$(grow "$UG")"
as_user authenticated "$UG" "INSERT INTO public.user_progress (user_id, streak_freezes_first_pro_grant_done, streak_freezes_available) VALUES ('$UG', true, 3) ON CONFLICT (user_id) DO UPDATE SET streak_freezes_first_pro_grant_done = excluded.streak_freezes_first_pro_grant_done, streak_freezes_available = excluded.streak_freezes_available;" >/dev/null 2>&1
check "G4 an older build's upsert of the first-PRO flag changes nothing on an owned row (and does not fail)" "$(echo "$G0" | cut -d'|' -f1-7)|7" "$(grow "$UG")"

as_user authenticated "$UG" "UPDATE public.user_progress SET streak_progress_version = 9223372036854775807 WHERE user_id = '$UG';" >/dev/null 2>&1
check "G5 a direct write cannot move the version (up: every later settle would fail at version + 1)" "$(echo "$G0" | cut -d'|' -f7)" "$(grow "$UG" | cut -d'|' -f7)"
as_user authenticated "$UG" "UPDATE public.user_progress SET streak_progress_version = 0 WHERE user_id = '$UG';" >/dev/null 2>&1
check "G5b ... nor down" "$(echo "$G0" | cut -d'|' -f7)" "$(grow "$UG" | cut -d'|' -f7)"

pg -c "UPDATE public.streak_settle_config SET enabled = false" >/dev/null
as_user authenticated "$UG" "UPDATE public.user_progress SET streak_freezes_available = 2, streak_freezes_first_pro_grant_done = true, streak_freezes_server_owned = false WHERE user_id = '$UG';" >/dev/null 2>&1
check "G6 switch off: the freeze columns are writable again (the old path), the ownership flag still is not" "2|t|t" "$(grow "$UG" | cut -d'|' -f1,4,6)"
pg -c "UPDATE public.streak_settle_config SET enabled = true" >/dev/null

as_user authenticated "$UH" "INSERT INTO public.user_progress (user_id, streak_freezes_available, streak_freezes_server_owned, streak_freezes_last_gap_reset, streak_progress_version) VALUES ('$UH', 3, true, '2020-01-01', 9223372036854775807);" >/dev/null 2>&1
check "G7 a direct INSERT cannot create an owned row, a gap date or a maximal version" "3||-|f|-|f|1000000000000|-" "$(grow "$UH")"
UI='aaaaaaaa-0000-4000-8000-0000000000e3'
as_user authenticated "$UI" "INSERT INTO public.user_progress (user_id, streak_progress_version) VALUES ('$UI', -5);" >/dev/null 2>&1
check "G7b ... nor a negative one" "0" "$(grow "$UI" | cut -d'|' -f7)"
as_user authenticated "$UH" "$ATTACK '$UH';" >/dev/null 2>&1
as_user authenticated "$UH" "UPDATE public.user_progress SET streak_progress_version = 9223372036854775807 WHERE user_id = '$UH';" >/dev/null 2>&1
check "G8b a row that is NOT owned yet keeps its version too (the first settle would fail at version + 1)" "1000000000000" "$(grow "$UH" | cut -d'|' -f7)"
check "G8 a row that is NOT owned yet: the old path's direct writes still land; ownership and the gap date do not" "3|1999-01-01|2020-01-06|t|-|f" "$(grow "$UH" | cut -d'|' -f1-6)"

out=$(as_user authenticated "$UH" "SELECT (public.settle_streak_freezes('$TODAY', '[]')) ->> 'status';" 2>&1 | grep -v '^$' | tail -1)
check "G9 the settle function still writes through the guard: status ok" "ok" "$out"
check "G9b ... the row became owned and the version moved by one" "t|1000000000001" "$(grow "$UH" | cut -d'|' -f6,7)"

pg -c "UPDATE public.streak_settle_config SET enabled = false" >/dev/null
out=$(as_user authenticated "$UH" "SELECT coalesce(public.update_streak_progress('$UH', 1000000000001, 1, ARRAY['2026-12-01'], null)::text, 'NULL');" 2>&1 | grep -v '^$' | tail -1)
check "G10 switch off: the old RPC writes an owned row; the guard does not fire inside a SECURITY DEFINER function (its version write lands)" "1000000000002|1|2026-12-01" "$out|$(grow "$UH" | cut -d'|' -f1,2)"
pg -c "UPDATE public.streak_settle_config SET enabled = true" >/dev/null

as_user service_role "" "UPDATE public.user_progress SET streak_freezes_available = 0, streak_freezes_server_owned = false WHERE user_id = '$UH';" >/dev/null 2>&1
check "G11 server code (the service role) is not held by the guard" "0|f" "$(grow "$UH" | cut -d'|' -f1,6)"

# G13: delete, then insert again, must not hand an owned row back to the old path.
as_user authenticated "$UG" "SELECT public.settle_streak_freezes('$TODAY', '[]');" >/dev/null 2>&1
out=$(as_user authenticated "$UG" "\\set VERBOSITY verbose
DELETE FROM public.user_progress WHERE user_id = '$UG';" 2>&1 | grep -c 'ERROR:  42501: a server-owned progress row cannot be deleted by a client')
check "G13 a direct DELETE of an owned row is refused with 42501, the row stays" "1|1" "$out|$(pg -t -A -c "select count(*) from public.user_progress where user_id='$UG'")"
out=$(as_user authenticated "$UI" "DELETE FROM public.user_progress WHERE user_id = '$UI';" 2>&1 | grep -c 'cannot be deleted')
check "G13b a row that is not owned can still be deleted by its user" "0|0" "$out|$(pg -t -A -c "select count(*) from public.user_progress where user_id='$UI'")"
pg -c "UPDATE public.streak_settle_config SET enabled = false" >/dev/null
as_user authenticated "$UG" "DELETE FROM public.user_progress WHERE user_id = '$UG';" >/dev/null 2>&1
check "G13c switch off: an owned row can be deleted (the old path owns the columns again)" "0" "$(pg -t -A -c "select count(*) from public.user_progress where user_id='$UG'")"
pg -c "UPDATE public.streak_settle_config SET enabled = true" >/dev/null
as_user authenticated "$UG" "SELECT public.settle_streak_freezes('$TODAY', '[]');" >/dev/null 2>&1
# No switch row at all reads as switch off (the settle answers `disabled` in that state).
pg -c "CREATE TABLE t.cfg_keep AS SELECT * FROM public.streak_settle_config; DELETE FROM public.streak_settle_config" >/dev/null
as_user authenticated "$UG" "DELETE FROM public.user_progress WHERE user_id = '$UG';" >/dev/null 2>&1
check "G13e no switch row: an owned row can be deleted (same as switch off)" "0" "$(pg -t -A -c "select count(*) from public.user_progress where user_id='$UG'")"
pg -c "INSERT INTO public.streak_settle_config SELECT * FROM t.cfg_keep" >/dev/null
as_user authenticated "$UG" "SELECT public.settle_streak_freezes('$TODAY', '[]');" >/dev/null 2>&1
as_user service_role "" "DELETE FROM public.user_progress WHERE user_id = '$UG';" >/dev/null 2>&1
check "G13d the service role (account deletion) deletes an owned row" "0" "$(pg -t -A -c "select count(*) from public.user_progress where user_id='$UG'")"

check "G12 the guard function: SECURITY DEFINER, empty search_path, not executable by a user; one trigger with the role condition" 't|{"search_path=\"\""}|f|f|1' \
  "$(pg -t -A -c "select concat_ws('|', p.prosecdef, p.proconfig::text, has_function_privilege('authenticated', p.oid, 'execute'), has_function_privilege('anon', p.oid, 'execute'), (select count(*) from pg_trigger g where g.tgrelid = 'public.user_progress'::regclass and not g.tgisinternal and pg_get_triggerdef(g.oid) ilike '%BEFORE INSERT OR DELETE OR UPDATE%WHEN (%current_user%authenticated%anon%')) from pg_proc p where p.oid = 'public._user_progress_guard_freezes()'::regprocedure" | sed 's/^true/t/;s/|true/|t/g;s/|false/|f/g')"

echo
if [ "$FAILS" -eq 0 ]; then echo "ALL CASES PASSED"; exit 0; fi
echo "$FAILS CASE(S) FAILED"; exit 1
