-- Intent: public.user_sick_days, one row per user with the sick days the app stores (dates, whether each keeps the streak, and the workout to put back), and public.record_sick_days(), which keeps the newer of two copies and returns it
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: n/a   -- first month piece 3b, docs/plans/2026-12-29-first-month-3b-sick-days.md

-- Safe to run twice.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- days: {"2026-12-30": {"p": true, "o": {the day's schedule row}}}. The size is of the text, not of the stored
  -- (compressed) value: 100 bare days and a week or two of whole workouts.
  CREATE TABLE IF NOT EXISTS public.user_sick_days (
    user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    days       jsonb       NOT NULL,
    changed_at bigint      NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT user_sick_days_days_check CHECK (jsonb_typeof(days) = 'object' AND octet_length(days::text) <= 262144),
    -- A time no clock reaches (the year 2100) would never be beaten again.
    CONSTRAINT user_sick_days_changed_at_check CHECK (changed_at BETWEEN 0 AND 4102444800000)
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.user_sick_days ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_sick_days FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.user_sick_days TO authenticated;
  GRANT INSERT (user_id, days, changed_at, updated_at), UPDATE (days, changed_at, updated_at)
    ON TABLE public.user_sick_days TO authenticated;

  DROP POLICY IF EXISTS user_sick_days_select_own ON public.user_sick_days;
  CREATE POLICY user_sick_days_select_own ON public.user_sick_days
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_sick_days_insert_own ON public.user_sick_days;
  CREATE POLICY user_sick_days_insert_own ON public.user_sick_days
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_sick_days_update_own ON public.user_sick_days;
  CREATE POLICY user_sick_days_update_own ON public.user_sick_days
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);

  -- Runs with the caller's rights: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  -- p_at: the phone's time of the change, in ms, never later than the server's own. Without p_days it only reads.
  -- Returns {days, at, kept}, kept = the caller's days are the stored ones; null when nothing is stored.
  CREATE OR REPLACE FUNCTION public.record_sick_days(p_days jsonb, p_at bigint)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
  DECLARE
    v_uid  uuid := auth.uid();
    v_at   bigint := least(p_at, (extract(epoch FROM clock_timestamp()) * 1000)::bigint);
    v_kept boolean := false;
    v_out  jsonb;
  BEGIN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
    END IF;
    IF p_days IS NOT NULL THEN
      INSERT INTO public.user_sick_days AS s (user_id, days, changed_at, updated_at)
      VALUES (v_uid, p_days, v_at, now())
      ON CONFLICT (user_id) DO UPDATE
        SET days = excluded.days, changed_at = greatest(s.changed_at, excluded.changed_at), updated_at = excluded.updated_at
        WHERE s.changed_at < excluded.changed_at OR s.days = excluded.days;
      v_kept := FOUND;
    END IF;
    SELECT jsonb_build_object('days', s.days, 'at', s.changed_at, 'kept', v_kept) INTO v_out
      FROM public.user_sick_days s WHERE s.user_id = v_uid;
    RETURN v_out;
  END
  $fn$;

  REVOKE ALL ON FUNCTION public.record_sick_days(jsonb, bigint) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.record_sick_days(jsonb, bigint) TO authenticated;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_sick_days', p) THEN
      RAISE EXCEPTION 'user_sick_days: anon holds %', p;
    END IF;
    -- INSERT and UPDATE are granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.user_sick_days', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'user_sick_days: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.user_sick_days', 'SELECT') THEN
    RAISE EXCEPTION 'user_sick_days: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.record_sick_days(jsonb, bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_sick_days: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_sick_days(jsonb, bigint);
-- DROP TABLE public.user_sick_days;
