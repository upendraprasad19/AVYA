-- Intent: public.free_ai_windows, the date a user's free AI ends (4 weeks from the Monday of the plan's first week),
--   the one switch public.free_ai_config (off), and the functions the server and the app read the date with.
-- Destructive?: no   -- two new tables and four new functions; no existing object or row is touched
-- Rollback strategy: inline   -- instant: UPDATE public.free_ai_config SET is_on = false; full: the block at the end
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/2026-12-30-free-ai-end-date.md

-- Rehearsed by test/sql/free_ai_window_local.sh. A second run changes nothing.

DO $mig$
DECLARE
  p text;
  r text;
  t text;
BEGIN
  -- The foreign key takes a lock on public.users: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- One row per user, written once and never changed: a rebuilt plan, a hold week or a new phase must not move it.
  CREATE TABLE IF NOT EXISTS public.free_ai_windows (
    user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    ends_at    timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
  );

  -- One row: the only switch of the stop, for the server and the app.
  CREATE TABLE IF NOT EXISTS public.free_ai_config (
    id    boolean PRIMARY KEY DEFAULT true CHECK (id),
    is_on boolean NOT NULL DEFAULT false
  );
  INSERT INTO public.free_ai_config (id) VALUES (true) ON CONFLICT (id) DO NOTHING;

  -- No policy on either: nobody but the functions below and the server reads them.
  ALTER TABLE public.free_ai_windows ENABLE ROW LEVEL SECURITY;
  ALTER TABLE public.free_ai_config ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.free_ai_windows, public.free_ai_config FROM PUBLIC, anon, authenticated, service_role;
  GRANT SELECT ON TABLE public.free_ai_windows, public.free_ai_config TO service_role;

  -- What depends on the project and not on this file: the default privileges a new table receives.
  FOREACH t IN ARRAY ARRAY['public.free_ai_windows', 'public.free_ai_config'] LOOP
    FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
      FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
        IF has_table_privilege(r, t, p) <> (p = 'SELECT' AND r = 'service_role') THEN
          RAISE EXCEPTION '%: % privilege % is wrong', t, r, p;
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;
END
$mig$;

-- The instant after the first plan's last day: the Monday of the start day's week, 28 days on, 00:00 in India.
CREATE OR REPLACE FUNCTION public.free_ai_window_end(start_day date)
RETURNS timestamptz
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $fn$
  SELECT (start_day - (extract(isodow FROM start_day)::int - 1) + 28)::timestamp AT TIME ZONE 'Asia/Kolkata';
$fn$;

-- The end date of one user, whatever the switch says; called by the two functions below only. A stored row wins. It is
-- stored once the plan's start has arrived (a progress row can exist before it, and a date from the sign-up day alone
-- may be a week early), or 14 days after the sign-up without one. The owner can write user_profile, user_progress and
-- users.created_at over the API: the sign-up is auth.users', and the onboarding lies between it and now (also for
-- 'infinity' and '-infinity', which would make every call fail: the server lets an unread date through).
CREATE OR REPLACE FUNCTION public.free_ai_window_of(p_uid uuid)
RETURNS timestamptz
LANGUAGE plpgsql
SET search_path = ''
SET lock_timeout = '2s'
AS $fn$
DECLARE
  c_tz constant text := 'Asia/Kolkata';
  v_end timestamptz;
  v_stored timestamptz;
  v_onboarded timestamptz;
  v_signed_up timestamptz;
  v_started timestamptz;
  v_monday date;
BEGIN
  SELECT w.ends_at INTO v_end FROM public.free_ai_windows w WHERE w.user_id = p_uid;
  IF FOUND THEN
    RETURN v_end;
  END IF;

  SELECT a.created_at INTO v_signed_up FROM auth.users a WHERE a.id = p_uid;
  SELECT greatest(least(f.onboarding_completed_at, now()), v_signed_up) INTO v_onboarded
  FROM public.user_profile f WHERE f.user_id = p_uid AND f.onboarding_completed_at IS NOT NULL;
  IF v_onboarded IS NULL THEN
    RETURN public.free_ai_window_end((v_signed_up AT TIME ZONE c_tz)::date);
  END IF;

  -- 60 days on is past every allowed start; a later one could overflow in the zone conversion.
  SELECT CASE WHEN g.phase_started_at IS NOT NULL THEN least(g.phase_started_at, now() + interval '60 days') END
  INTO v_started FROM public.user_progress g WHERE g.user_id = p_uid;
  IF v_started IS NULL AND now() < v_signed_up + interval '14 days' THEN
    RETURN public.free_ai_window_end((v_onboarded AT TIME ZONE c_tz)::date);
  END IF;

  -- The owner can edit the start and every new phase overwrites it, so it only counts near the sign-up: from the
  -- Monday of that week to 14 days on (next Monday, and one week more for a sign-up around Sunday midnight).
  v_monday := date_trunc('week', v_onboarded AT TIME ZONE c_tz)::date;
  v_end := public.free_ai_window_end(
    least(greatest(coalesce((v_started AT TIME ZONE c_tz)::date, v_monday), v_monday), v_monday + 14));

  -- A row that cannot be stored now is stored by the next call; the answer is the same.
  BEGIN
    INSERT INTO public.free_ai_windows (user_id, ends_at) VALUES (p_uid, v_end) ON CONFLICT (user_id) DO NOTHING;
  EXCEPTION WHEN foreign_key_violation OR lock_not_available OR deadlock_detected
    OR read_only_sql_transaction THEN
    RETURN v_end;
  END;
  -- Another call may have stored it first: its row is the answer.
  SELECT w.ends_at INTO v_stored FROM public.free_ai_windows w WHERE w.user_id = p_uid;
  RETURN coalesce(v_stored, v_end);
END
$fn$;

-- The end date the server's functions act on: NULL = nothing ends (also for everybody while the switch is off). The
-- row is stored either way, so the dates are there before the switch is turned on.
CREATE OR REPLACE FUNCTION public.free_ai_ends_at(p_uid uuid)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_end timestamptz := public.free_ai_window_of(p_uid);
BEGIN
  IF EXISTS (SELECT 1 FROM public.free_ai_config c WHERE c.id AND c.is_on) THEN
    RETURN v_end;
  END IF;
  RETURN NULL;
END
$fn$;

-- The same for the signed-in user of the app. NULL for PRO, by the rule of _shared/subscription.ts: a phone that has not
-- read the subscription yet must not show a paying user the end.
CREATE OR REPLACE FUNCTION public.my_free_ai_ends_at()
RETURNS timestamptz
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT CASE WHEN NOT EXISTS (
    SELECT 1 FROM public.subscriptions s WHERE s.user_id = auth.uid() AND s.status = 'active' AND s.end_date > now()
  ) THEN w.ends_at END
  FROM (SELECT public.free_ai_ends_at(auth.uid()) AS ends_at) w;
$fn$;

REVOKE ALL ON FUNCTION public.free_ai_window_end(date) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.free_ai_window_of(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.free_ai_ends_at(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.my_free_ai_ends_at() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.free_ai_ends_at(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.my_free_ai_ends_at() TO authenticated;

DO $chk$
DECLARE
  r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
    IF has_function_privilege(r, 'public.free_ai_window_end(date)', 'EXECUTE')
       OR has_function_privilege(r, 'public.free_ai_window_of(uuid)', 'EXECUTE')
       OR has_function_privilege(r, 'public.free_ai_ends_at(uuid)', 'EXECUTE') <> (r = 'service_role')
       OR has_function_privilege(r, 'public.my_free_ai_ends_at()', 'EXECUTE') <> (r = 'authenticated') THEN
      RAISE EXCEPTION 'free AI functions: the privileges of % are wrong', r;
    END IF;
  END LOOP;
END
$chk$;

-- Every account that already finished onboarding gets its row now. The others get it on their first app start.
SELECT count(public.free_ai_window_of(f.user_id)) AS accounts_dated
FROM public.user_profile f WHERE f.onboarding_completed_at IS NOT NULL;

-- Rollback (commented):
-- DROP FUNCTION public.my_free_ai_ends_at();
-- DROP FUNCTION public.free_ai_ends_at(uuid);
-- DROP FUNCTION public.free_ai_window_of(uuid);
-- DROP FUNCTION public.free_ai_window_end(date);
-- DROP TABLE public.free_ai_config;
-- DROP TABLE public.free_ai_windows;
