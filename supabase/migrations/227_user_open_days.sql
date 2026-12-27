-- Intent: public.user_open_days, one row per user per IST day on which AVYA was on their screen, and public.record_open_day(), which adds that day and moves users.last_active_at forward
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: 7d1a04

-- DRAFT (supabase/local/drafts/README.md): applied only to throwaway databases. Safe to run twice. After the founder's
-- go it is copied byte for byte to its minted number.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- first_opened_at is the phone's first open of that day where the phone could say, the server's receipt time for a
  -- direct insert that says nothing, and NULL for a late send that cannot say (never the send time).
  CREATE TABLE IF NOT EXISTS public.user_open_days (
    user_id         uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    opened_on       date        NOT NULL,
    first_opened_at timestamptz DEFAULT now(),
    platform        text        NOT NULL,
    app_version     text        NOT NULL,
    PRIMARY KEY (user_id, opened_on),
    CONSTRAINT user_open_days_platform_check CHECK (platform IN ('android', 'ios', 'web')),
    CONSTRAINT user_open_days_app_version_check CHECK (length(app_version) BETWEEN 1 AND 32)
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.user_open_days ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_open_days FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.user_open_days TO authenticated;
  GRANT INSERT (user_id, opened_on, first_opened_at, platform, app_version)
    ON TABLE public.user_open_days TO authenticated;

  DROP POLICY IF EXISTS user_open_days_select_own ON public.user_open_days;
  CREATE POLICY user_open_days_select_own ON public.user_open_days
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  -- Own rows, and only a day from 7 days ago to today (IST), for the function and for a direct insert alike.
  DROP POLICY IF EXISTS user_open_days_insert_own ON public.user_open_days;
  CREATE POLICY user_open_days_insert_own ON public.user_open_days
    FOR INSERT TO authenticated WITH CHECK (
      (SELECT auth.uid()) = user_id
      AND opened_on BETWEEN (now() AT TIME ZONE 'Asia/Kolkata')::date - 7
                        AND (now() AT TIME ZONE 'Asia/Kolkata')::date);

  -- SECURITY INVOKER: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  CREATE OR REPLACE FUNCTION public.record_open_day(
    p_opened_on date, p_opened_at timestamptz, p_platform text, p_app_version text)
  RETURNS boolean
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
  DECLARE
    v_uid    uuid := auth.uid();
    v_today  date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
    v_at     timestamptz;
    v_active timestamptz;
  BEGIN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
    END IF;
    IF p_opened_on IS NULL OR p_opened_on > v_today OR p_opened_on < v_today - 7 THEN
      RAISE EXCEPTION USING errcode = '22023', message = 'opened_on outside the last 8 IST days';
    END IF;
    -- The phone's open time counts only when it belongs to that IST day and is not in the future.
    IF p_opened_at IS NOT NULL
       AND (p_opened_at AT TIME ZONE 'Asia/Kolkata')::date = p_opened_on
       AND p_opened_at <= now() + interval '5 minutes' THEN
      v_at := p_opened_at;
    ELSIF p_opened_on = v_today THEN
      v_at := now();
    END IF;

    INSERT INTO public.user_open_days (user_id, opened_on, first_opened_at, platform, app_version)
    VALUES (v_uid, p_opened_on, v_at, p_platform, p_app_version)
    ON CONFLICT (user_id, opened_on) DO NOTHING;

    -- Today's call: now. A late day: when they were seen then, else its first moment. Never backwards.
    v_active := CASE
      WHEN p_opened_on = v_today THEN now()
      ELSE coalesce(v_at, p_opened_on::timestamp AT TIME ZONE 'Asia/Kolkata')
    END;
    UPDATE public.users
       SET last_active_at = v_active
     WHERE id = v_uid
       AND (last_active_at IS NULL OR last_active_at < v_active);

    RETURN true;
  END
  $fn$;

  REVOKE ALL ON FUNCTION public.record_open_day(date, timestamptz, text, text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.record_open_day(date, timestamptz, text, text) TO authenticated;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_open_days', p) THEN
      RAISE EXCEPTION 'user_open_days: anon holds %', p;
    END IF;
    -- INSERT is granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.user_open_days', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'user_open_days: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF has_function_privilege('anon', 'public.record_open_day(date, timestamptz, text, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_open_day: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_open_day(date, timestamptz, text, text);
-- DROP TABLE public.user_open_days;
