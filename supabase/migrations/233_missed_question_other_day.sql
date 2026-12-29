-- Intent: an answer about another day than the one the server asked about by a message takes the week, instead of being dropped (public.record_missed_question, first month 3e)
-- Destructive?: no   -- one function is replaced and one column grant added; no row is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end
-- Linked diagnose-doc: n/a   -- found by the code review of PR 740, before any build that calls it was out

-- The server asked about Monday, nobody opened the app, and Tuesday was missed too: Home asks about Tuesday, and what is
-- said there used to meet Monday's row and go nowhere. The row's day changes only while nothing was answered.
-- Safe to run twice.

CREATE OR REPLACE FUNCTION public.record_missed_question(
  p_week_start date, p_missed_on date, p_part_of_day text, p_answer text, p_note text, p_outcome text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_uid   uuid := auth.uid();
  v_today date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
  v_row   public.missed_workout_questions;
  v_part  text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
  END IF;
  -- One day ahead for a phone clock that runs fast; older weeks are of no use to anybody.
  IF p_missed_on IS NULL OR p_missed_on > v_today + 1 OR p_missed_on < v_today - 35 THEN
    RAISE EXCEPTION USING errcode = '22023', message = 'missed_on out of range';
  END IF;
  INSERT INTO public.missed_workout_questions AS q
    (user_id, week_start, missed_on, part_of_day, answer, note, outcome)
  VALUES (v_uid, p_week_start, p_missed_on, p_part_of_day, p_answer, p_note, p_outcome)
  ON CONFLICT (user_id, week_start) DO UPDATE SET
    missed_on   = excluded.missed_on,
    part_of_day = coalesce(q.part_of_day, excluded.part_of_day),
    note        = CASE WHEN q.answer IS NULL THEN excluded.note ELSE q.note END,
    answer      = coalesce(q.answer, excluded.answer),
    outcome     = CASE WHEN q.answer IS NULL OR q.answer = excluded.answer
                       THEN coalesce(q.outcome, excluded.outcome) ELSE q.outcome END,
    updated_at  = now()
  WHERE q.missed_on = excluded.missed_on
     OR (q.answer IS NULL AND q.outcome IS NULL
         AND (excluded.answer IS NOT NULL OR excluded.outcome IS NOT NULL));
  SELECT * INTO v_row FROM public.missed_workout_questions
   WHERE user_id = v_uid AND week_start = p_week_start;
  SELECT m.part_of_day INTO v_part FROM public.missed_workout_questions m
   WHERE m.user_id = v_uid AND m.part_of_day IS NOT NULL ORDER BY m.week_start DESC LIMIT 1;
  RETURN jsonb_build_object('missed_on', v_row.missed_on, 'answer', v_row.answer, 'note', v_row.note,
    'outcome', v_row.outcome, 'part_of_day', v_part);
END
$fn$;

REVOKE ALL ON FUNCTION public.record_missed_question(date, date, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_missed_question(date, date, text, text, text, text) TO authenticated;
-- The function runs with the caller's rights.
GRANT UPDATE (missed_on) ON TABLE public.missed_workout_questions TO authenticated;

-- Rollback (commented):
-- REVOKE UPDATE (missed_on) ON TABLE public.missed_workout_questions FROM authenticated;
-- and the CREATE OR REPLACE FUNCTION public.record_missed_question of migration 230.
