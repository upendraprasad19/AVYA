-- test/sql/oi530_schedule_week_rows_local_cases.sql
--
-- Cases for the OI-530 Landing B migration draft (test/sql/oi530_schedule_week_rows_draft.sql). LOCAL ONLY: run by
-- test/sql/oi530_schedule_week_rows_local.sh inside a disposable supabase/postgres container, never against the live project
-- (it inserts and deletes fixture users). Every case RAISEs on failure; the last line printed is the summary.
\set ON_ERROR_STOP 1
SET client_min_messages = warning;

-- Fixtures: users A and B.
DELETE FROM public.users WHERE id IN ('00000000-0000-4000-8000-00000000000a', '00000000-0000-4000-8000-00000000000b');
INSERT INTO public.users (id) VALUES ('00000000-0000-4000-8000-00000000000a'), ('00000000-0000-4000-8000-00000000000b');

-- T1 touch trigger, week rows: an identical re-upsert is a no-op (no new row version, updated_at kept); a change stamps it.
DO $t1$
DECLARE
  v_ts1 timestamptz; v_x1 xid; v_ts2 timestamptz; v_x2 xid; v_ts3 timestamptz;
BEGIN
  INSERT INTO public.user_schedule_weeks (user_id, week_start, days, updated_at)
  VALUES ('00000000-0000-4000-8000-00000000000a', '2026-11-23', '{"schedule_2026-11-24": {"status": "planned"}}',
          '2026-11-01 00:00:00+00');
  SELECT updated_at, xmin INTO v_ts1, v_x1 FROM public.user_schedule_weeks
   WHERE user_id = '00000000-0000-4000-8000-00000000000a' AND week_start = '2026-11-23';
  INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
  VALUES ('00000000-0000-4000-8000-00000000000a', '2026-11-23', '{"schedule_2026-11-24": {"status": "planned"}}')
  ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;
  SELECT updated_at, xmin INTO v_ts2, v_x2 FROM public.user_schedule_weeks
   WHERE user_id = '00000000-0000-4000-8000-00000000000a' AND week_start = '2026-11-23';
  IF v_ts2 IS DISTINCT FROM v_ts1 OR v_x2 IS DISTINCT FROM v_x1 THEN
    RAISE EXCEPTION 'T1 FAIL: identical upsert wrote a new version (ts % -> %, xmin % -> %)', v_ts1, v_ts2, v_x1, v_x2;
  END IF;
  INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
  VALUES ('00000000-0000-4000-8000-00000000000a', '2026-11-23', '{"schedule_2026-11-24": {"status": "completed"}}')
  ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;
  SELECT updated_at INTO v_ts3 FROM public.user_schedule_weeks
   WHERE user_id = '00000000-0000-4000-8000-00000000000a' AND week_start = '2026-11-23';
  IF v_ts3 <= v_ts1 THEN
    RAISE EXCEPTION 'T1 FAIL: a real change kept updated_at (% -> %)', v_ts1, v_ts3;
  END IF;
  RAISE NOTICE 'T1 ok';
END
$t1$;

-- T2 touch trigger, plan row: same rule on the (user_id) arbiter.
DO $t2$
DECLARE
  v_ts1 timestamptz; v_x1 xid; v_ts2 timestamptz; v_x2 xid; v_ts3 timestamptz;
BEGIN
  INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks, updated_at)
  VALUES ('00000000-0000-4000-8000-00000000000a', '{"phase": 1}', '2026-11-02', '2026-11-29', '["2026-11-23"]',
          '2026-11-01 00:00:00+00');
  SELECT updated_at, xmin INTO v_ts1, v_x1 FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
  VALUES ('00000000-0000-4000-8000-00000000000a', '{"phase": 1}', '2026-11-02', '2026-11-29', '["2026-11-23"]')
  ON CONFLICT (user_id) DO UPDATE SET plan = EXCLUDED.plan, plan_start_date = EXCLUDED.plan_start_date,
    plan_end_date = EXCLUDED.plan_end_date, weeks = EXCLUDED.weeks;
  SELECT updated_at, xmin INTO v_ts2, v_x2 FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  IF v_ts2 IS DISTINCT FROM v_ts1 OR v_x2 IS DISTINCT FROM v_x1 THEN
    RAISE EXCEPTION 'T2 FAIL: identical plan upsert wrote a new version';
  END IF;
  UPDATE public.user_workout_plan SET weeks = '["2026-11-23", "2026-11-30"]'
   WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  SELECT updated_at INTO v_ts3 FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  IF v_ts3 <= v_ts1 THEN
    RAISE EXCEPTION 'T2 FAIL: a manifest change kept updated_at';
  END IF;
  RAISE NOTICE 'T2 ok';
END
$t2$;

-- Seed one row of user B for the RLS cases (as the owner).
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
VALUES ('00000000-0000-4000-8000-00000000000b', '2026-11-23', '{"schedule_2026-11-25": {"status": "planned"}}');
INSERT INTO public.user_workout_plan (user_id, weeks) VALUES ('00000000-0000-4000-8000-00000000000b', '["2026-11-23"]');

-- R1-R5 RLS, acting as user A through PostgREST's role and claim.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000000a', true);
DO $r$
DECLARE
  n int;
BEGIN
  -- R1 B's rows are invisible.
  SELECT count(*) INTO n FROM public.user_schedule_weeks WHERE user_id = '00000000-0000-4000-8000-00000000000b';
  IF n <> 0 THEN RAISE EXCEPTION 'R1 FAIL: A sees % of B''s week rows', n; END IF;
  SELECT count(*) INTO n FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000b';
  IF n <> 0 THEN RAISE EXCEPTION 'R1 FAIL: A sees B''s plan row'; END IF;
  -- R2 A sees its own.
  SELECT count(*) INTO n FROM public.user_schedule_weeks WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  IF n <> 1 THEN RAISE EXCEPTION 'R2 FAIL: A sees % own week rows', n; END IF;
  -- R3 A cannot insert as B.
  BEGIN
    INSERT INTO public.user_schedule_weeks (user_id, week_start) VALUES ('00000000-0000-4000-8000-00000000000b', '2026-11-30');
    RAISE EXCEPTION 'R3 FAIL: A inserted a week row for B';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.user_workout_plan (user_id) VALUES ('00000000-0000-4000-8000-00000000000b')
    ON CONFLICT (user_id) DO UPDATE SET weeks = '[]';
    RAISE EXCEPTION 'R3 FAIL: A upserted B''s plan row';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- R4 A's update of B's rows touches nothing; A cannot move its own row to B.
  UPDATE public.user_schedule_weeks SET days = '{}' WHERE user_id = '00000000-0000-4000-8000-00000000000b';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'R4 FAIL: A updated % of B''s rows', n; END IF;
  BEGIN
    UPDATE public.user_schedule_weeks SET user_id = '00000000-0000-4000-8000-00000000000b'
     WHERE user_id = '00000000-0000-4000-8000-00000000000a';
    RAISE EXCEPTION 'R4 FAIL: A re-owned its row to B';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- R4b the same re-own with NO column filter: with a WHERE on a column Postgres also checks the new row against the SELECT
  --     policy, which hides the UPDATE policy's WITH CHECK; without one, WITH CHECK is the only guard.
  BEGIN
    UPDATE public.user_workout_plan SET user_id = '00000000-0000-4000-8000-00000000000c';
    RAISE EXCEPTION 'R4b FAIL: A re-owned its plan row with no filter';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL;
    WHEN raise_exception THEN RAISE;
    WHEN OTHERS THEN RAISE EXCEPTION 'R4b FAIL: expected 42501, got % (%)', SQLSTATE, SQLERRM;
  END;
  -- R4c the same unfiltered re-own on the weeks table (migration review P2-1: R4 alone is masked by the SELECT policy).
  BEGIN
    UPDATE public.user_schedule_weeks SET user_id = '00000000-0000-4000-8000-00000000000c';
    RAISE EXCEPTION 'R4c FAIL: A re-owned its week rows with no filter';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL;
    WHEN raise_exception THEN RAISE;
    WHEN OTHERS THEN RAISE EXCEPTION 'R4c FAIL: expected 42501, got % (%)', SQLSTATE, SQLERRM;
  END;
  -- R5 no delete policy: A deletes nothing, not even its own row.
  DELETE FROM public.user_schedule_weeks WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'R5 FAIL: A deleted % own week rows', n; END IF;
  DELETE FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000a';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'R5 FAIL: A deleted its plan row'; END IF;
  RAISE NOTICE 'R1-R5 ok';
END
$r$;
COMMIT;

-- R6 anon: no privilege at all.
BEGIN;
SET LOCAL ROLE anon;
DO $a$
BEGIN
  BEGIN
    PERFORM 1 FROM public.user_schedule_weeks LIMIT 1;
    RAISE EXCEPTION 'R6 FAIL: anon read user_schedule_weeks';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM 1 FROM public.user_workout_plan LIMIT 1;
    RAISE EXCEPTION 'R6 FAIL: anon read user_workout_plan';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RAISE NOTICE 'R6 ok';
END
$a$;
COMMIT;

-- F1 FK cascade: deleting a user removes both kinds of row (the DPDP delete-account path deletes public.users).
DO $f$
DECLARE
  n int;
BEGIN
  DELETE FROM public.users WHERE id = '00000000-0000-4000-8000-00000000000b';
  SELECT (SELECT count(*) FROM public.user_schedule_weeks WHERE user_id = '00000000-0000-4000-8000-00000000000b')
       + (SELECT count(*) FROM public.user_workout_plan WHERE user_id = '00000000-0000-4000-8000-00000000000b') INTO n;
  IF n <> 0 THEN RAISE EXCEPTION 'F1 FAIL: % rows survived the user delete', n; END IF;
  RAISE NOTICE 'F1 ok';
END
$f$;

-- P1 the launch-pull index exists with the (user_id, updated_at, week_start) key.
DO $p$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'user_schedule_weeks'
                  AND indexdef LIKE '%(user_id, updated_at, week_start)%') THEN
    RAISE EXCEPTION 'P1 FAIL: launch-pull index missing';
  END IF;
  RAISE NOTICE 'P1 ok';
END
$p$;

SELECT 'ALL CASES PASSED';
