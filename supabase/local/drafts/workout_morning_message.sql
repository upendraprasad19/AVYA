-- Intent: the early workout message that takes the place of the morning message (first month 2a-2): a third kind `morning` in the workout reminder's rule and claim, and the pick `workout_morning_due`
-- Destructive?: no   -- a check is widened, two functions are re-created with the same arguments, one is new; no row is changed
-- Rollback strategy: inline   -- at the end of the file (set DISABLE_WORKOUT_REMINDER_TIMING=true first)
-- Linked diagnose-doc: n/a   -- first month piece 2a-2, docs/plans/2026-12-29-first-month-2a2-early-message.md

-- Needs migration 220 and public.user_day_cards (2a-1). `early` and `evening` answer what 220 answers.
-- Service role only, the caller's own rights, as 220. Safe to run twice.

DO $swap$
BEGIN
  SET LOCAL lock_timeout = '5s';
  ALTER TABLE public.workout_reminder_sends DROP CONSTRAINT IF EXISTS workout_reminder_sends_kind_check;
  ALTER TABLE public.workout_reminder_sends
    ADD CONSTRAINT workout_reminder_sends_kind_check CHECK (kind IN ('early', 'morning', 'evening'));
END
$swap$;

COMMENT ON TABLE public.workout_reminder_sends IS
  'One row per user, the last IST day a workout reminder was claimed. At most one a day, but the evening one may follow a morning one (first month 2a-2).';

-- The rule, the only place it exists (u, f, w, m as in 220). `morning`: whoever has a usual time and no early reminder,
-- because it would fall at or before the morning message. From f on, until the training; with the morning message on
-- not after the quarter in which that one goes out, so this one never follows it. morning-alert, which sends both,
-- runs from 03:30 to 12:15.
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
  on_ boolean := coalesce(p_morning_on, true);
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('early', 'morning', 'evening') THEN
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
    IF on_ THEN
      has_early := f > (w / 15) * 15;
    ELSE
      has_early := f >= w;
    END IF;
  END IF;

  IF p_kind = 'early' THEN
    RETURN has_early AND m >= u - 30 AND m < u;
  END IF;
  IF p_kind = 'morning' THEN
    -- f is NULL without a usual time: not open. 210 is 03:30, 705 is 11:45.
    RETURN coalesce(NOT has_early AND f BETWEEN 210 AND 705 AND m >= f AND m < u
                    AND (NOT on_ OR m / 15 <= w / 15), false);
  END IF;
  RETURN NOT has_early OR m >= u;
END;
$function$;

-- The claim: at most one reminder a day, but the 21:00 one may still follow a `morning` one, once.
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
        AND NOT (s.sent_day = p_day AND s.kind = 'morning' AND p_kind = 'evening')
    ) THEN 'taken' ELSE 'ok' END;
  END IF;
  INSERT INTO public.workout_reminder_sends AS s (user_id, sent_day, kind, claimed_at)
  VALUES (p_user, p_day, p_kind, p_now)
  ON CONFLICT (user_id) DO UPDATE
    SET sent_day = excluded.sent_day, kind = excluded.kind, claimed_at = excluded.claimed_at
    WHERE s.sent_day < excluded.sent_day
       OR (s.sent_day = excluded.sent_day AND s.kind = 'morning' AND excluded.kind = 'evening');
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN CASE WHEN v_rows = 1 THEN 'ok' ELSE 'taken' END;
END;
$function$;

-- The pick for `morning`: whose app shows a workout to do today, and who may be due now. It does not know the morning
-- message preference, so it asks both ways; the claim asks again with the real one. The app fills user_day_cards only
-- from the build that can take this message on.
CREATE OR REPLACE FUNCTION public.workout_morning_due(
  p_offset int, p_limit int, p_now timestamptz DEFAULT now()
) RETURNS TABLE (user_id uuid, usual_minute int)
LANGUAGE sql STABLE
SET search_path TO ''
AS $function$
  SELECT p.user_id,
         substr(btrim(p.preferred_workout_time), 1, 2)::int * 60 + substr(btrim(p.preferred_workout_time), 4, 2)::int
  FROM public.user_profile p
  JOIN public.user_day_cards c ON c.user_id = p.user_id
  WHERE c.days ? to_char(p_now AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD')
    AND (public.workout_reminder_open(p.preferred_workout_time, p.wake_up_time, true, 'morning', p_now)
         OR public.workout_reminder_open(p.preferred_workout_time, p.wake_up_time, false, 'morning', p_now))
    AND NOT EXISTS (
      SELECT 1 FROM public.workout_reminder_sends s
      WHERE s.user_id = p.user_id AND s.sent_day >= (p_now AT TIME ZONE 'Asia/Kolkata')::date
    )
  ORDER BY p.user_id
  OFFSET greatest(p_offset, 0)
  LIMIT least(greatest(p_limit, 1), 1000);
$function$;

REVOKE ALL ON FUNCTION public.workout_reminder_open(text, time, boolean, text, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.workout_morning_due(int, int, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.workout_reminder_open(text, time, boolean, text, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.workout_morning_due(int, int, timestamptz) TO service_role;

DO $check$
DECLARE
  fn text;
  n int := 0;
BEGIN
  FOR fn IN SELECT q.oid::regprocedure::text FROM pg_proc q JOIN pg_namespace s ON s.oid = q.pronamespace
            WHERE s.nspname = 'public'
              AND q.proname IN ('workout_reminder_open', 'workout_reminder_claim', 'workout_morning_due') LOOP
    n := n + 1;
    IF has_function_privilege('anon', fn, 'EXECUTE') OR has_function_privilege('authenticated', fn, 'EXECUTE') THEN
      RAISE EXCEPTION '%: a client role may execute it', fn;
    END IF;
    IF NOT has_function_privilege('service_role', fn, 'EXECUTE') THEN
      RAISE EXCEPTION '%: service_role may not execute it', fn;
    END IF;
  END LOOP;
  IF n <> 3 THEN
    RAISE EXCEPTION 'workout_morning_message: % functions, expected 3 (an extra signature?)', n;
  END IF;
END
$check$;

-- Rollback (inline): the functions first, so nothing writes `morning` any more, then the rows, then the check.
-- DROP FUNCTION public.workout_morning_due(int, int, timestamptz);
-- CREATE OR REPLACE FUNCTION public.workout_reminder_open(
--   p_usual text, p_wake time, p_morning_on boolean, p_kind text, p_now timestamptz
-- ) RETURNS boolean
-- LANGUAGE plpgsql STABLE
-- SET search_path TO ''
-- AS $function$
-- DECLARE
--   t text := btrim(p_usual);
--   u int;
--   f int;
--   w int := coalesce(extract(hour FROM p_wake) * 60 + extract(minute FROM p_wake), 420)::int;
--   m int := (extract(hour FROM p_now AT TIME ZONE 'Asia/Kolkata') * 60
--             + extract(minute FROM p_now AT TIME ZONE 'Asia/Kolkata'))::int;
--   has_early boolean;
-- BEGIN
--   IF p_kind IS NULL OR p_kind NOT IN ('early', 'evening') THEN
--     RAISE EXCEPTION 'workout_reminder_open: unknown kind' USING ERRCODE = '22023';
--   END IF;
--   IF p_now IS NULL THEN
--     RAISE EXCEPTION 'workout_reminder_open: no time' USING ERRCODE = '22004';
--   END IF;
--   IF t ~ '^([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9])?$' THEN
--     u := substr(t, 1, 2)::int * 60 + substr(t, 4, 2)::int;
--   END IF;
--
--   IF u IS NULL OR u < 30 THEN
--     has_early := false;
--   ELSE
--     f := ((u - 30 + 14) / 15) * 15;
--     IF coalesce(p_morning_on, true) THEN
--       has_early := f > (w / 15) * 15;
--     ELSE
--       has_early := f >= w;
--     END IF;
--   END IF;
--
--   IF p_kind = 'early' THEN
--     RETURN has_early AND m >= u - 30 AND m < u;
--   END IF;
--   RETURN NOT has_early OR m >= u;
-- END;
-- $function$;
-- CREATE OR REPLACE FUNCTION public.workout_reminder_claim(
--   p_user uuid, p_day date, p_kind text, p_morning_on boolean, p_dry boolean DEFAULT false, p_now timestamptz DEFAULT now()
-- ) RETURNS text
-- LANGUAGE plpgsql VOLATILE
-- SET search_path TO ''
-- AS $function$
-- DECLARE
--   v_usual text;
--   v_wake  time;
--   v_rows  int;
-- BEGIN
--   IF p_user IS NULL OR p_day IS NULL THEN
--     RAISE EXCEPTION 'workout_reminder_claim: null argument' USING ERRCODE = '22004';
--   END IF;
--   IF p_day <> (p_now AT TIME ZONE 'Asia/Kolkata')::date THEN
--     RETURN 'not_open';
--   END IF;
--   SELECT p.preferred_workout_time, p.wake_up_time INTO v_usual, v_wake
--   FROM public.user_profile p WHERE p.user_id = p_user;
--   IF NOT public.workout_reminder_open(v_usual, v_wake, p_morning_on, p_kind, p_now) THEN
--     RETURN 'not_open';
--   END IF;
--   IF p_dry THEN
--     RETURN CASE WHEN EXISTS (
--       SELECT 1 FROM public.workout_reminder_sends s WHERE s.user_id = p_user AND s.sent_day >= p_day
--     ) THEN 'taken' ELSE 'ok' END;
--   END IF;
--   INSERT INTO public.workout_reminder_sends AS s (user_id, sent_day, kind, claimed_at)
--   VALUES (p_user, p_day, p_kind, p_now)
--   ON CONFLICT (user_id) DO UPDATE
--     SET sent_day = excluded.sent_day, kind = excluded.kind, claimed_at = excluded.claimed_at
--     WHERE s.sent_day < excluded.sent_day;
--   GET DIAGNOSTICS v_rows = ROW_COUNT;
--   RETURN CASE WHEN v_rows = 1 THEN 'ok' ELSE 'taken' END;
-- END;
-- $function$;
-- UPDATE public.workout_reminder_sends SET kind = 'early' WHERE kind = 'morning';
-- ALTER TABLE public.workout_reminder_sends DROP CONSTRAINT workout_reminder_sends_kind_check;
-- ALTER TABLE public.workout_reminder_sends
--   ADD CONSTRAINT workout_reminder_sends_kind_check CHECK (kind IN ('early', 'evening'));
