-- test/sql/oi530_week_rows_topup.sql
--
-- OI-530 Landing D case (d) (docs/plans/oi530-landing-d-cleanup.md 3.4, live step L1). Reviewed OPERATOR SQL, NOT a
-- migration: sent with execute_sql on the founder's go, byte-identical to this file (sha256 of the sent text = sha256
-- of this file), and ONLY when the cleanup gate (test/sql/oi530_cleanup_gate.sql) reports h_unchanged = false.
--
-- Same rules as test/sql/oi530_week_rows_backfill.sql, but only for a user whose qualifying bundle has NO plan row
-- (a bundle an old build created after the backfill, for a user with no device on the new build). A user WITH a plan
-- row is never touched: a new build already pushed that user's weeks and plan, and its rows win. Both inserts are
-- ON CONFLICT DO NOTHING. No "tables empty" precondition (they are not). Postcondition: every qualifying bundle has a
-- plan row. One transaction; any failure rolls the whole file back. Rehearsed by test/sql/oi530_plan_json_cleanup_local.sh.
--
-- Both tables the inserts read are locked first: under READ COMMITTED each statement below sees its own snapshot, so
-- without the locks a new build could commit a user's plan row between the two inserts (B-pass seat B, F5: that user
-- would still get bundle week rows), or an old build could rewrite a bundle between them (delta seat F2: week rows from
-- one version, the plan row from another). SHARE ROW EXCLUSIVE blocks writes to user_progress and user_workout_plan (a
-- client's push waits at most this file's few milliseconds, or the 5 s lock_timeout aborts it with nothing changed)
-- and still allows reads. Order user_progress then user_workout_plan; a deadlock is bounded the same way.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
LOCK TABLE public.user_progress IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.user_workout_plan IN SHARE ROW EXCLUSIVE MODE;

DO $guard$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'ShareRowExclusiveLock')
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_workout_plan'::regclass AND mode = 'ShareRowExclusiveLock') THEN
    RAISE EXCEPTION 'oi530 top-up: lock or timeout not in force; nothing changed';
  END IF;
END
$guard$;

-- user_schedule_weeks: one row per (user, IST Monday) of each qualifying bundle WITHOUT a plan row. Runs before the
-- plan-row insert below, so its NOT EXISTS sees the plan-row table as it was when the file took its locks.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1),
       jsonb_object_agg(e.key, e.value)
FROM public.user_progress p
CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                                   THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) e
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
  AND NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = p.user_id)
  AND e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$'
  AND pg_input_is_valid(substr(e.key, 10), 'date')
  AND e.value <> 'null'::jsonb
GROUP BY p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1)
ON CONFLICT (user_id, week_start) DO NOTHING;

-- user_workout_plan: one row per qualifying bundle WITHOUT a plan row (the backfill's rules for the dates and the
-- manifest).
INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
SELECT p.user_id, p.plan_json -> 'plan',
       CASE WHEN jsonb_typeof(p.plan_json -> 'plan_start_date') = 'string' THEN p.plan_json ->> 'plan_start_date' END,
       CASE WHEN jsonb_typeof(p.plan_json -> 'plan_end_date') = 'string' THEN p.plan_json ->> 'plan_end_date' END,
       COALESCE((SELECT jsonb_agg(w ORDER BY w) FROM (
         SELECT DISTINCT to_char(substr(k, 10)::date - (extract(isodow FROM substr(k, 10)::date)::int - 1),
                                 'YYYY-MM-DD') AS w
         FROM jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                             THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) s(k, v)
         WHERE k ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(k, 10), 'date')
           AND v <> 'null'::jsonb) x), '[]'::jsonb)
FROM public.user_progress p
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
  AND NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = p.user_id)
ON CONFLICT (user_id) DO NOTHING;

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_progress p
             WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
               AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
               AND NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = p.user_id)) THEN
    RAISE EXCEPTION 'oi530 top-up: a qualifying bundle still has no plan row; rolled back';
  END IF;
END
$post$;

COMMIT;
