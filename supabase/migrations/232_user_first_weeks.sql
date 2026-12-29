-- Intent: public.user_first_weeks, one row per account that signed up on a build with the first-week card: which of its steps happened, each with the IST day it first did, and public.record_first_week(), which adds the caller's marks and returns them all
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: n/a   -- first month piece 4, docs/plans/2026-12-29-first-month-4-first-week.md

-- Safe to run twice.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- marks: {"started": "2026-12-30", "time_set": "2026-12-30"}. Only ever added to; the first day of each stands.
  CREATE TABLE IF NOT EXISTS public.user_first_weeks (
    user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    marks      jsonb       NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT user_first_weeks_marks_check CHECK (jsonb_typeof(marks) = 'object' AND octet_length(marks::text) <= 1024
      AND marks - ARRAY['started', 'rest_asked', 'time_asked', 'time_set', 'push_on', 'workout', 'meal', 'coach', 'all_done'] = '{}'::jsonb)
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.user_first_weeks ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_first_weeks FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.user_first_weeks TO authenticated;
  GRANT INSERT (user_id, marks, updated_at), UPDATE (marks, updated_at) ON TABLE public.user_first_weeks TO authenticated;

  DROP POLICY IF EXISTS user_first_weeks_select_own ON public.user_first_weeks;
  CREATE POLICY user_first_weeks_select_own ON public.user_first_weeks
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_first_weeks_insert_own ON public.user_first_weeks;
  CREATE POLICY user_first_weeks_insert_own ON public.user_first_weeks
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_first_weeks_update_own ON public.user_first_weeks;
  CREATE POLICY user_first_weeks_update_own ON public.user_first_weeks
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);

  -- Runs with the caller's rights: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  CREATE OR REPLACE FUNCTION public.record_first_week(p_marks jsonb)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
  DECLARE
    v_uid   uuid := auth.uid();
    v_new   jsonb;
    v_marks jsonb;
  BEGIN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
    END IF;
    -- What is no mark is left out, so one bad value keeps nothing else from being stored.
    SELECT jsonb_object_agg(e.key, e.value) INTO v_new
      FROM jsonb_each(CASE WHEN jsonb_typeof(p_marks) = 'object' THEN p_marks ELSE '{}'::jsonb END) e
     WHERE e.key = ANY (ARRAY['started', 'rest_asked', 'time_asked', 'time_set', 'push_on', 'workout', 'meal', 'coach', 'all_done'])
       AND e.value #>> '{}' ~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' AND jsonb_typeof(e.value) = 'string'
       -- One day ahead for a phone clock that runs fast. The dates sort as text.
       AND e.value #>> '{}' <= ((now() AT TIME ZONE 'Asia/Kolkata')::date + 1)::text;
    -- An account that signed up before this never gets a row: it only asks.
    IF v_new IS NOT NULL THEN
      INSERT INTO public.user_first_weeks AS f (user_id, marks, updated_at)
      SELECT v_uid, v_new, now()
       WHERE v_new ? 'started' OR EXISTS (SELECT 1 FROM public.user_first_weeks x WHERE x.user_id = v_uid)
      ON CONFLICT (user_id) DO UPDATE
        -- The earlier day of each mark: a phone that was offline may bring it late.
        SET marks = (SELECT jsonb_object_agg(m.key, m.day)
                       FROM (SELECT a.key, min(a.day) AS day
                               FROM (SELECT * FROM jsonb_each_text(f.marks) AS t(key, day)
                                     UNION ALL SELECT * FROM jsonb_each_text(excluded.marks) AS t(key, day)) a
                              GROUP BY a.key) m),
            updated_at = excluded.updated_at
       WHERE EXISTS (SELECT 1 FROM jsonb_each_text(excluded.marks) AS n(key, day)
                      WHERE NOT f.marks ? n.key OR n.day < f.marks ->> n.key);
    END IF;
    SELECT f.marks INTO v_marks FROM public.user_first_weeks f WHERE f.user_id = v_uid;
    RETURN coalesce(v_marks, '{}'::jsonb);
  END
  $fn$;

  REVOKE ALL ON FUNCTION public.record_first_week(jsonb) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.record_first_week(jsonb) TO authenticated;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_first_weeks', p) THEN
      RAISE EXCEPTION 'user_first_weeks: anon holds %', p;
    END IF;
    -- INSERT and UPDATE are granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.user_first_weeks', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'user_first_weeks: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.user_first_weeks', 'SELECT') THEN
    RAISE EXCEPTION 'user_first_weeks: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.record_first_week(jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_first_week: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_first_week(jsonb);
-- DROP TABLE public.user_first_weeks;
