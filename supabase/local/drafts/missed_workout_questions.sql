-- Intent: public.missed_workout_questions, one row per user and IST week with the missed workout Home asked about and what the person answered, and public.record_missed_question(), which merges the caller's row and returns it
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: n/a   -- first month piece 3a, docs/plans/2026-12-29-first-month-3a-missed-card.md

-- Safe to run twice.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  CREATE TABLE IF NOT EXISTS public.missed_workout_questions (
    user_id     uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    week_start  date        NOT NULL,
    missed_on   date        NOT NULL,
    part_of_day text,
    answer      text,
    note        text,
    outcome     text,
    asked_at    timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, week_start),
    CONSTRAINT missed_workout_questions_week_check CHECK (extract(isodow FROM week_start) = 1),
    -- Monday to Saturday: a Sunday's next day is in another week.
    CONSTRAINT missed_workout_questions_day_check CHECK (missed_on BETWEEN week_start AND week_start + 5),
    CONSTRAINT missed_workout_questions_part_check CHECK (part_of_day IN ('morning', 'evening')),
    CONSTRAINT missed_workout_questions_answer_check
      CHECK (answer IN ('no_time', 'too_tired', 'forgot', 'no_gym', 'sick', 'hurt', 'other', 'closed')),
    CONSTRAINT missed_workout_questions_note_check CHECK (char_length(note) <= 200),
    CONSTRAINT missed_workout_questions_outcome_check CHECK (outcome IN ('moved', 'tonight', 'not_now', 'done'))
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.missed_workout_questions ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.missed_workout_questions FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.missed_workout_questions TO authenticated;
  GRANT INSERT (user_id, week_start, missed_on, part_of_day, answer, note, outcome),
        UPDATE (part_of_day, answer, note, outcome, updated_at)
    ON TABLE public.missed_workout_questions TO authenticated;

  DROP POLICY IF EXISTS missed_workout_questions_select_own ON public.missed_workout_questions;
  CREATE POLICY missed_workout_questions_select_own ON public.missed_workout_questions
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS missed_workout_questions_insert_own ON public.missed_workout_questions;
  CREATE POLICY missed_workout_questions_insert_own ON public.missed_workout_questions
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS missed_workout_questions_update_own ON public.missed_workout_questions;
  CREATE POLICY missed_workout_questions_update_own ON public.missed_workout_questions
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);

  -- Runs with the caller's rights: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  -- The first day of a week, its first answer and its first outcome win: what another phone sent is kept and returned.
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
      part_of_day = coalesce(q.part_of_day, excluded.part_of_day),
      note        = CASE WHEN q.answer IS NULL THEN excluded.note ELSE q.note END,
      answer      = coalesce(q.answer, excluded.answer),
      outcome     = CASE WHEN q.answer IS NULL OR q.answer = excluded.answer
                         THEN coalesce(q.outcome, excluded.outcome) ELSE q.outcome END,
      updated_at  = now()
    WHERE q.missed_on = excluded.missed_on;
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

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.missed_workout_questions', p) THEN
      RAISE EXCEPTION 'missed_workout_questions: anon holds %', p;
    END IF;
    -- INSERT and UPDATE are granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.missed_workout_questions', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'missed_workout_questions: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.missed_workout_questions', 'SELECT') THEN
    RAISE EXCEPTION 'missed_workout_questions: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.record_missed_question(date, date, text, text, text, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_missed_question: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_missed_question(date, date, text, text, text, text);
-- DROP TABLE public.missed_workout_questions;
