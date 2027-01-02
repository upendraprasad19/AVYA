-- Intent: AS7 (OI-708): the workout reminder at the usual training time. One table that remembers the last day a user
--   got the workout reminder, and four functions the Edge Function `workout-window-closing` uses: the rule, the pick,
--   the claim and the release.
-- Destructive?: no   -- a new table and new functions; no existing row, column or function touched
-- Rollback strategy: inline   -- at the end of the file (set DISABLE_WORKOUT_REMINDER_TIMING=true first)
-- Linked diagnose-doc: n/a (feature; plan docs/plans/athlete-state-as7-server-reminder.md)
--
-- Service role only: row security on with no policy, every privilege revoked from PUBLIC, anon and authenticated, on the
-- table and on each function (the platform grants EXECUTE on a new public function to anon and authenticated directly).
-- The functions run with the caller's own rights. They live in `public` because service_role has no usage on `private`.
-- The app never reads any of this and it does not sync, so there is no updated_at / deleted_at.
-- Safe to run twice (supabase/local/drafts/README.md).

CREATE TABLE IF NOT EXISTS public.workout_reminder_sends (
  user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  sent_day   date        NOT NULL,
  kind       text        NOT NULL CHECK (kind IN ('early', 'evening')),
  claimed_at timestamptz NOT NULL
);

COMMENT ON TABLE public.workout_reminder_sends IS
  'AS7: one row per user, the last IST day the workout reminder was claimed. At most one workout reminder per user per IST day.';

ALTER TABLE public.workout_reminder_sends ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.workout_reminder_sends FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.workout_reminder_sends TO service_role;

-- The rule (plan section 3), the only place it exists.
--   u  the usual training time in minutes, NULL when the text is not HH:MM or HH:MM:SS (seconds ignored)
--   f  the first quarter hour at or after u - 30: the nominal moment of the reminder
--   w  the wake-up time in minutes, 07:00 when empty (when morning-alert sends to such a user)
--   m  the IST minute of the day of p_now
-- A user has an early reminder when u >= 30 and f is after the quarter of the morning message (message on), or not
-- before the wake-up time (message off). That depends on f, never on m, so the second tick cannot send what the first
-- one left out.
CREATE OR REPLACE FUNCTION public.workout_reminder_open(
  p_usual text, p_wake time, p_morning_on boolean, p_kind text, p_now timestamptz
) RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path TO ''
AS $function$
DECLARE
  t text := btrim(p_usual);
  u int;
  f int;
  w int := coalesce(extract(hour FROM p_wake) * 60 + extract(minute FROM p_wake), 420)::int;
  m int := (extract(hour FROM p_now AT TIME ZONE 'Asia/Kolkata') * 60
            + extract(minute FROM p_now AT TIME ZONE 'Asia/Kolkata'))::int;
  has_early boolean;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('early', 'evening') THEN
    RAISE EXCEPTION 'workout_reminder_open: unknown kind' USING ERRCODE = '22023';
  END IF;
  IF p_now IS NULL THEN
    RAISE EXCEPTION 'workout_reminder_open: no time' USING ERRCODE = '22004';
  END IF;
  IF t ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$' THEN
    u := substr(t, 1, 2)::int * 60 + substr(t, 4, 2)::int;
  END IF;

  IF u IS NULL OR u < 30 THEN
    has_early := false;
  ELSE
    f := ((u - 30 + 14) / 15) * 15;
    IF coalesce(p_morning_on, true) THEN
      has_early := f > (w / 15) * 15;
    ELSE
      has_early := f >= w;
    END IF;
  END IF;

  IF p_kind = 'early' THEN
    RETURN has_early AND m >= u - 30 AND m < u;
  END IF;
  RETURN NOT has_early OR m >= u;
END;
$function$;

-- The pick: who may be due for the early reminder now and was not reminded today. It does not know the morning-message
-- preference and asks as if it were off, which is always the wider answer; the claim asks again with the real one.
CREATE OR REPLACE FUNCTION public.workout_reminder_due(
  p_offset int, p_limit int, p_now timestamptz DEFAULT now()
) RETURNS TABLE (user_id uuid, usual_minute int)
LANGUAGE sql STABLE
SET search_path TO ''
AS $function$
  SELECT p.user_id,
         substr(btrim(p.preferred_workout_time), 1, 2)::int * 60 + substr(btrim(p.preferred_workout_time), 4, 2)::int
  FROM public.user_profile p
  WHERE p.preferred_workout_time IS NOT NULL
    AND public.workout_reminder_open(p.preferred_workout_time, p.wake_up_time, false, 'early', p_now)
    AND NOT EXISTS (
      SELECT 1 FROM public.workout_reminder_sends s
      WHERE s.user_id = p.user_id AND s.sent_day >= (p_now AT TIME ZONE 'Asia/Kolkata')::date
    )
  ORDER BY p.user_id
  OFFSET greatest(p_offset, 0)
  LIMIT least(greatest(p_limit, 1), 1000);
$function$;

-- The claim, directly before a push: 'ok' (send), 'not_open' (not now), 'taken' (already reminded today).
CREATE OR REPLACE FUNCTION public.workout_reminder_claim(
  p_user uuid, p_day date, p_kind text, p_morning_on boolean, p_dry boolean DEFAULT false, p_now timestamptz DEFAULT now()
) RETURNS text
LANGUAGE plpgsql VOLATILE
SET search_path TO ''
AS $function$
DECLARE
  v_usual text;
  v_wake  time;
  v_rows  int;
BEGIN
  IF p_user IS NULL OR p_day IS NULL THEN
    RAISE EXCEPTION 'workout_reminder_claim: null argument' USING ERRCODE = '22004';
  END IF;
  IF p_day <> (p_now AT TIME ZONE 'Asia/Kolkata')::date THEN
    RETURN 'not_open';
  END IF;
  SELECT p.preferred_workout_time, p.wake_up_time INTO v_usual, v_wake
  FROM public.user_profile p WHERE p.user_id = p_user;
  IF NOT public.workout_reminder_open(v_usual, v_wake, p_morning_on, p_kind, p_now) THEN
    RETURN 'not_open';
  END IF;
  IF p_dry THEN
    RETURN CASE WHEN EXISTS (
      SELECT 1 FROM public.workout_reminder_sends s WHERE s.user_id = p_user AND s.sent_day >= p_day
    ) THEN 'taken' ELSE 'ok' END;
  END IF;
  INSERT INTO public.workout_reminder_sends AS s (user_id, sent_day, kind, claimed_at)
  VALUES (p_user, p_day, p_kind, p_now)
  ON CONFLICT (user_id) DO UPDATE
    SET sent_day = excluded.sent_day, kind = excluded.kind, claimed_at = excluded.claimed_at
    WHERE s.sent_day < excluded.sent_day;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN CASE WHEN v_rows = 1 THEN 'ok' ELSE 'taken' END;
END;
$function$;

-- The release, only after a definite refusal of the push: the user can be claimed again today.
CREATE OR REPLACE FUNCTION public.workout_reminder_release(p_user uuid, p_day date, p_kind text) RETURNS boolean
LANGUAGE plpgsql VOLATILE
SET search_path TO ''
AS $function$
DECLARE
  v_rows int;
BEGIN
  UPDATE public.workout_reminder_sends s SET sent_day = p_day - 1
  WHERE s.user_id = p_user AND s.sent_day = p_day AND s.kind = p_kind;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows = 1;
END;
$function$;

REVOKE ALL ON FUNCTION public.workout_reminder_open(text, time, boolean, text, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.workout_reminder_due(int, int, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.workout_reminder_release(uuid, date, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.workout_reminder_open(text, time, boolean, text, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.workout_reminder_due(int, int, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.workout_reminder_release(uuid, date, text) TO service_role;

DO $check$
DECLARE
  r text;
  p text;
  fn text;
  n int;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
      IF has_table_privilege(r, 'public.workout_reminder_sends', p) THEN
        RAISE EXCEPTION 'workout_reminder_sends: % still holds %', r, p;
      END IF;
    END LOOP;
  END LOOP;
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE'] LOOP
    IF NOT has_table_privilege('service_role', 'public.workout_reminder_sends', p) THEN
      RAISE EXCEPTION 'workout_reminder_sends: service_role is missing %', p;
    END IF;
  END LOOP;
  FOREACH p IN ARRAY ARRAY['DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
    IF has_table_privilege('service_role', 'public.workout_reminder_sends', p) THEN
      RAISE EXCEPTION 'workout_reminder_sends: service_role holds %', p;
    END IF;
  END LOOP;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.workout_reminder_sends'::regclass) THEN
    RAISE EXCEPTION 'workout_reminder_sends: row level security is off';
  END IF;
  SELECT count(*) INTO n FROM pg_proc q JOIN pg_namespace s ON s.oid = q.pronamespace
  WHERE s.nspname = 'public' AND q.proname LIKE 'workout\_reminder\_%';
  IF n <> 4 THEN
    RAISE EXCEPTION 'workout_reminder: % functions, expected 4 (an extra signature?)', n;
  END IF;
  FOR fn IN SELECT q.oid::regprocedure::text FROM pg_proc q JOIN pg_namespace s ON s.oid = q.pronamespace
            WHERE s.nspname = 'public' AND q.proname LIKE 'workout\_reminder\_%' LOOP
    IF has_function_privilege('anon', fn, 'EXECUTE') OR has_function_privilege('authenticated', fn, 'EXECUTE') THEN
      RAISE EXCEPTION '%: a client role may execute it', fn;
    END IF;
    IF NOT has_function_privilege('service_role', fn, 'EXECUTE') THEN
      RAISE EXCEPTION '%: service_role may not execute it', fn;
    END IF;
  END LOOP;
END
$check$;

-- Rollback (inline):
-- DROP FUNCTION public.workout_reminder_release(uuid, date, text);
-- DROP FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz);
-- DROP FUNCTION public.workout_reminder_due(int, int, timestamptz);
-- DROP FUNCTION public.workout_reminder_open(text, time, boolean, text, timestamptz);
-- DROP TABLE public.workout_reminder_sends;
