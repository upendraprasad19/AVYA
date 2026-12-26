-- Intent: Schedule sync by week row (OI-530 Landing B): public.user_schedule_weeks (one row per user per IST Mon-Sun week, the week's schedule_<date> rows) and public.user_workout_plan (the plan object, the window and the manifest of weeks the device holds), each with own-row RLS, no delete policy, anon revoked and a no-op-suppressing touch trigger.
-- Destructive?: no   -- two new tables, two new trigger functions in `private`, one index; no existing table, row, column or grant is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file; nothing reads the tables until the client switches enable_sched_week_push / enable_sched_week_restore and the EF flag are on (all default OFF)
-- Linked diagnose-doc: n/a   -- a cost change, not a bug fix; plan docs/plans/oi530-per-day-schedule-sync.md sections 5.1 and 5.2

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed here
-- (test/sql/oi530_schedule_week_rows_local.sh); after the founder's go it is copied byte for byte to its minted number.

-- New tables take no lock on any live table, but the FK to public.users takes a SHARE ROW EXCLUSIVE lock on users for the
-- ADD of the constraint: give up after 5 s instead of queueing app queries behind it. Transaction-local.
SET LOCAL lock_timeout = '5s';

-- 1. One row per user per IST Monday. `days` = {"schedule_<YYYY-MM-DD>": <the full local row>} for that week's local keys,
--    the same per-key content user_progress.plan_json.schedules carries today. Written with a plain upsert
--    (onConflict user_id,week_start); the client never sends updated_at.
CREATE TABLE IF NOT EXISTS public.user_schedule_weeks (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  week_start date NOT NULL,
  days jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, week_start)
);

-- The launch pull: rows of one user changed at or after a watermark, ordered (updated_at, week_start).
CREATE INDEX IF NOT EXISTS idx_user_schedule_weeks_user_updated
  ON public.user_schedule_weeks (user_id, updated_at, week_start);

-- 2. One row per user: the plan object, the phase window, and `weeks` = the sorted week_start dates (YYYY-MM-DD strings)
--    for which the pushing device holds at least one schedule_* key. Readers ignore a week row not listed here.
CREATE TABLE IF NOT EXISTS public.user_workout_plan (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  plan jsonb,
  plan_start_date text,
  plan_end_date text,
  weeks jsonb NOT NULL DEFAULT '[]'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 3. RLS: own rows only; select / insert / update, NO delete policy (the client never deletes; the FK cascade and the
--    service role do). anon gets nothing.
ALTER TABLE public.user_schedule_weeks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_workout_plan ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.user_schedule_weeks FROM anon;
REVOKE ALL ON TABLE public.user_workout_plan FROM anon;
-- authenticated keeps exactly SELECT / INSERT / UPDATE (and DELETE, which RLS denies: no delete policy). TRUNCATE is not
-- subject to RLS, and REFERENCES / TRIGGER have no use for an API client; PostgREST cannot issue any of them, so this is
-- hardening, not a reachable hole (migration review P2-3).
REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_schedule_weeks FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_workout_plan FROM authenticated;

DROP POLICY IF EXISTS user_schedule_weeks_select_own ON public.user_schedule_weeks;
CREATE POLICY user_schedule_weeks_select_own ON public.user_schedule_weeks
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
DROP POLICY IF EXISTS user_schedule_weeks_insert_own ON public.user_schedule_weeks;
CREATE POLICY user_schedule_weeks_insert_own ON public.user_schedule_weeks
  FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
DROP POLICY IF EXISTS user_schedule_weeks_update_own ON public.user_schedule_weeks;
CREATE POLICY user_schedule_weeks_update_own ON public.user_schedule_weeks
  FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS user_workout_plan_select_own ON public.user_workout_plan;
CREATE POLICY user_workout_plan_select_own ON public.user_workout_plan
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
DROP POLICY IF EXISTS user_workout_plan_insert_own ON public.user_workout_plan;
CREATE POLICY user_workout_plan_insert_own ON public.user_workout_plan
  FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
DROP POLICY IF EXISTS user_workout_plan_update_own ON public.user_workout_plan;
CREATE POLICY user_workout_plan_update_own ON public.user_workout_plan
  FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

-- 4. Touch triggers. A re-sent identical row is dropped (RETURN NULL: no write, updated_at kept, so the launch watermark
--    does not move); a real change stamps updated_at. The client never sends updated_at, so an ON CONFLICT DO UPDATE
--    leaves it out of SET and NEW.updated_at = OLD.updated_at for the no-op comparison. In `private` (PostgREST-invisible,
--    like migration 149's guard), SECURITY INVOKER, search_path pinned.
CREATE OR REPLACE FUNCTION private.user_schedule_weeks_touch()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $function$
BEGIN
  IF NEW IS NOT DISTINCT FROM OLD THEN
    RETURN NULL;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.user_workout_plan_touch()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $function$
BEGIN
  IF NEW IS NOT DISTINCT FROM OLD THEN
    RETURN NULL;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_user_schedule_weeks_touch ON public.user_schedule_weeks;
CREATE TRIGGER trg_user_schedule_weeks_touch
  BEFORE UPDATE ON public.user_schedule_weeks
  FOR EACH ROW EXECUTE FUNCTION private.user_schedule_weeks_touch();

DROP TRIGGER IF EXISTS trg_user_workout_plan_touch ON public.user_workout_plan;
CREATE TRIGGER trg_user_workout_plan_touch
  BEFORE UPDATE ON public.user_workout_plan
  FOR EACH ROW EXECUTE FUNCTION private.user_workout_plan_touch();

-- 5. Self-check: RLS on, no anon privilege, no TRUNCATE/REFERENCES/TRIGGER for authenticated, no delete policy, both
--    triggers present and enabled. Aborts the migration otherwise.
DO $check$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['user_schedule_weeks', 'user_workout_plan'] LOOP
    IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass) THEN
      RAISE EXCEPTION 'oi530: RLS is off on %', t;
    END IF;
    IF has_table_privilege('anon', 'public.' || t, 'SELECT')
       OR has_table_privilege('anon', 'public.' || t, 'INSERT')
       OR has_table_privilege('anon', 'public.' || t, 'UPDATE')
       OR has_table_privilege('anon', 'public.' || t, 'DELETE') THEN
      RAISE EXCEPTION 'oi530: anon holds a privilege on %', t;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = t AND cmd IN ('DELETE', 'ALL')) THEN
      RAISE EXCEPTION 'oi530: % has a delete-capable policy', t;
    END IF;
    IF has_table_privilege('authenticated', 'public.' || t, 'TRUNCATE')
       OR has_table_privilege('authenticated', 'public.' || t, 'REFERENCES')
       OR has_table_privilege('authenticated', 'public.' || t, 'TRIGGER') THEN
      RAISE EXCEPTION 'oi530: authenticated holds TRUNCATE, REFERENCES or TRIGGER on %', t;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'trg_' || t || '_touch'
                   AND NOT tgisinternal AND tgenabled <> 'D') THEN
      RAISE EXCEPTION 'oi530: touch trigger missing or disabled on %', t;
    END IF;
  END LOOP;
END
$check$;

-- Rollback (commented; run as one transaction):
-- DROP TABLE IF EXISTS public.user_schedule_weeks;
-- DROP TABLE IF EXISTS public.user_workout_plan;
-- DROP FUNCTION IF EXISTS private.user_schedule_weeks_touch();
-- DROP FUNCTION IF EXISTS private.user_workout_plan_touch();
