-- Intent: public.test_accounts, the marked list of accounts left out of the founder's numbers, and public.founder_first_month_counts(), who comes back after signing up, as counts only, for the 08:00 digest
-- Destructive?: no   -- a new table and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the digest says "unreadable" for this block without the function
-- Linked diagnose-doc: n/a   -- first month piece 6, docs/plans/2026-12-29-first-month-6-who-comes-back.md

-- Safe to run twice. Both are for the service role alone: nobody's app reads or writes them.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  CREATE TABLE IF NOT EXISTS public.test_accounts (
    user_id   uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    marked_at timestamptz NOT NULL DEFAULT now()
  );
  ALTER TABLE public.test_accounts ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.test_accounts FROM PUBLIC, anon, authenticated;

  -- Null instead of a number where it cannot be known yet: days of opening are recorded only since some day.
  CREATE OR REPLACE FUNCTION public.founder_first_month_counts(
    p_today date DEFAULT (now() AT TIME ZONE 'Asia/Kolkata')::date)
  RETURNS jsonb
  LANGUAGE sql
  STABLE
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
    WITH people AS MATERIALIZED (
      SELECT u.id, (u.created_at AT TIME ZONE 'Asia/Kolkata')::date AS joined, u.onboarding_completed IS TRUE AS signed_up
        FROM public.users u
       WHERE u.created_at >= (p_today - 35)::timestamp AT TIME ZONE 'Asia/Kolkata'
         AND u.is_deleted IS NOT TRUE
         AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.user_id = u.id)
    ), week AS (
      -- Everyone here has had a next day.
      SELECT w.*, f.marks FROM people w LEFT JOIN public.user_first_weeks f ON f.user_id = w.id
       WHERE w.joined BETWEEN p_today - 8 AND p_today - 2
    ), fortnight AS (
      SELECT w.id, (SELECT count(DISTINCT l.date) FROM public.workout_logs l
                     WHERE l.user_id = w.id AND l.date BETWEEN w.joined AND w.joined + 13) AS workouts
        FROM people w WHERE w.joined BETWEEN p_today - 21 AND p_today - 14
    ), month AS (
      SELECT w.id FROM people w WHERE w.joined BETWEEN p_today - 35 AND p_today - 29
    ), opens AS (
      SELECT min(o.opened_on) AS since FROM public.user_open_days o
    )
    SELECT jsonb_build_object(
      'joined', (SELECT count(*) FROM week),
      'next_day', CASE WHEN (SELECT since FROM opens) <= p_today - 7 THEN
        (SELECT count(*) FROM week w WHERE EXISTS (
          SELECT 1 FROM public.user_open_days o WHERE o.user_id = w.id AND o.opened_on = w.joined + 1)) END,
      -- An app that records the days it is opened records the first one. No day up to the next one: an older app then,
      -- even when a newer one has recorded days since.
      'next_unknown', (SELECT count(*) FROM week w WHERE NOT EXISTS (
        SELECT 1 FROM public.user_open_days o WHERE o.user_id = w.id AND o.opened_on <= w.joined + 1)),
      'signed_up', (SELECT count(*) FROM week WHERE signed_up),
      -- An app from before the first month knows neither the time nor the permission.
      'older_app', (SELECT count(*) FROM week WHERE signed_up AND marks IS NULL),
      'time_set', (SELECT count(*) FROM week WHERE marks ? 'time_set'),
      'push_on', (SELECT count(*) FROM week WHERE marks ? 'push_on'),
      'first_workout', (SELECT count(*) FROM week w WHERE EXISTS (
        SELECT 1 FROM public.workout_logs l WHERE l.user_id = w.id)),
      'first_meal', (SELECT count(*) FROM week w WHERE EXISTS (
        SELECT 1 FROM public.nutrition_logs n WHERE n.user_id = w.id
           AND (n.entries IS NULL OR n.entries <> '[]'::jsonb))),
      'fortnight', (SELECT count(*) FROM fortnight),
      'three_workouts', (SELECT count(*) FROM fortnight WHERE workouts >= 3),
      'month_joined', CASE WHEN (SELECT since FROM opens) <= p_today - 28 THEN (SELECT count(*) FROM month) END,
      'month_here', CASE WHEN (SELECT since FROM opens) <= p_today - 28 THEN
        (SELECT count(*) FROM month m WHERE EXISTS (
          SELECT 1 FROM public.user_open_days o WHERE o.user_id = m.id AND o.opened_on BETWEEN p_today - 7 AND p_today)) END,
      'month_unknown', (SELECT count(*) FROM month m WHERE NOT EXISTS (
        SELECT 1 FROM public.user_open_days o WHERE o.user_id = m.id)),
      'marked', (SELECT count(*) FROM public.test_accounts),
      -- Why a workout was missed, seven days up to yesterday. Only how often each answer was given: never the words.
      'missed', coalesce((SELECT jsonb_object_agg(a.answer, a.n) FROM (
        SELECT q.answer, count(*) AS n FROM public.missed_workout_questions q
         WHERE q.missed_on BETWEEN p_today - 7 AND p_today - 1 AND q.answer <> 'closed'
           AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.user_id = q.user_id)
           AND NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = q.user_id AND u.is_deleted)
         GROUP BY q.answer) a), '{}'::jsonb));
  $fn$;

  REVOKE ALL ON FUNCTION public.founder_first_month_counts(date) FROM PUBLIC, anon, authenticated;
  GRANT EXECUTE ON FUNCTION public.founder_first_month_counts(date) TO service_role;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.test_accounts', p) OR has_table_privilege('authenticated', 'public.test_accounts', p) THEN
      RAISE EXCEPTION 'test_accounts: an app role holds %', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.test_accounts', 'SELECT') THEN
    RAISE EXCEPTION 'test_accounts: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.founder_first_month_counts(date)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.founder_first_month_counts(date)', 'EXECUTE') THEN
    RAISE EXCEPTION 'founder_first_month_counts: an app role may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.founder_first_month_counts(date);
-- DROP TABLE public.test_accounts;
