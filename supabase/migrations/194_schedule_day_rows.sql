-- Intent: public.schedule_day_rows (OI-538 Landing 4a): the app's schedule as the server jobs read it. For each requested user, the schedule_<YYYY-MM-DD> rows of every week row whose IST Monday the user's user_workout_plan.weeks manifest lists (the rule every client reader and partial_day_loader.ts apply), as (user_id, day, type, status, completed_at, reason, workout_name), paged, without the exercise arrays.
-- Destructive?: no   -- one new read-only function; no table, row, column, policy or grant of an existing object is touched
-- Rollback strategy: inline   -- DROP FUNCTION IF EXISTS public.schedule_day_rows(uuid[], date, date, integer, integer); (commented at the end)
-- Linked diagnose-doc: 2026-12-01-server-pushes-follow-the-week-strip-85e99f

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed here
-- (test/sql/schedule_day_rows_local.sh); after review it is copied byte for byte to supabase/migrations/194_schedule_day_rows.sql
-- (number reserved: mig/194) and applied.

-- Callers: _shared/schedule_rows.ts loadScheduleDays (streak-guardian, workout-window-closing; later the rank and coach reads).
-- Caps: at most 100 users and 70 IST days per call, pages of at most 1000 rows (PostgREST's db-max-rows); the caller slices
-- longer spans and pages with p_offset / p_limit until a short page.
--
-- Rules, each mirroring the app or the existing server reader:
--   * a week counts only when user_workout_plan.weeks (a jsonb array of 'YYYY-MM-DD' Monday strings) lists its week_start
--     (partial_day_loader.ts: `r.weeks.includes(monday)`); a missing plan row lists nothing;
--   * weeks whose Monday is in [date_trunc('week', p_from), p_to], so a mid-week p_from keeps its own week;
--   * only keys matching ^schedule_YYYY-MM-DD$ whose date is a real calendar day (checked by arithmetic, never by a cast
--     that can raise: one bad key must not fail the read for 100 users), whose value is a JSON object, and whose date lies
--     in the row's OWN week (week_start <= day < week_start + 7), so (user_id, day) is unique and OFFSET paging cannot
--     skip or repeat a row; the app ignores non-date keys too (_scheduleRowBounds, workout_repository.dart);
--   * ORDER BY user_id, day, week_start: a total order even when two LISTED rows that are not Mondays overlap (no
--     schema check forces a Monday): both rows come back, the later week last, as the app's restore merges listed
--     weeks in week_start order and the later one overwrites (sync_sched_weeks.dart restoreScheduleWeeks);
--   * a `days` value that is not an object yields nothing (jsonb_each would raise on it);
--   * `kv` and `valid` are MATERIALIZED so no later condition is pushed below the filter that guards a cast (`::int` of
--     a key part, `make_date`): an inlined CTE lets the planner evaluate them in any order.
-- The text columns are the row's own values (`->>`), absent keys as NULL; the server ports (_shared/strip_day.ts,
-- _shared/streak_fresh.ts) apply the app's defaults.

SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.schedule_day_rows(
  p_user_ids uuid[],
  p_from date,
  p_to date,
  p_offset integer,
  p_limit integer
)
RETURNS TABLE (
  user_id uuid,
  day date,
  type text,
  status text,
  completed_at text,
  reason text,
  workout_name text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
#variable_conflict use_column
BEGIN
  IF p_user_ids IS NULL OR p_from IS NULL OR p_to IS NULL OR p_offset IS NULL OR p_limit IS NULL THEN
    RAISE EXCEPTION 'schedule_day_rows: null argument' USING ERRCODE = '22004';
  END IF;
  IF cardinality(p_user_ids) > 100 THEN
    RAISE EXCEPTION 'schedule_day_rows: at most 100 users per call' USING ERRCODE = '22023';
  END IF;
  IF p_to < p_from OR p_to - p_from > 69 THEN
    RAISE EXCEPTION 'schedule_day_rows: the span must be 1 to 70 days' USING ERRCODE = '22023';
  END IF;
  IF p_offset < 0 OR p_limit < 1 THEN
    RAISE EXCEPTION 'schedule_day_rows: bad page' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  WITH plans AS (
    SELECT p.user_id, p.weeks
    FROM public.user_workout_plan p
    WHERE p.user_id = ANY (p_user_ids)
      AND jsonb_typeof(p.weeks) = 'array'
  ),
  wk AS (
    SELECT w.user_id, w.week_start, w.days
    FROM public.user_schedule_weeks w
    JOIN plans pl ON pl.user_id = w.user_id
    WHERE w.week_start >= date_trunc('week', p_from::timestamp)::date
      AND w.week_start <= p_to
      AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))
      AND jsonb_typeof(w.days) = 'object'
  ),
  kv AS MATERIALIZED (
    SELECT wk.user_id, wk.week_start, e.key AS k, e.value AS v,
           substr(e.key, 10, 4)::int AS y, substr(e.key, 15, 2)::int AS m, substr(e.key, 18, 2)::int AS d
    FROM wk
    CROSS JOIN LATERAL jsonb_each(wk.days) e
    WHERE e.key ~ '^schedule_[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      AND jsonb_typeof(e.value) = 'object'
  ),
  valid AS MATERIALIZED (
    SELECT kv.user_id, kv.week_start, kv.v, make_date(kv.y, kv.m, kv.d) AS dt
    FROM kv
    WHERE kv.y >= 1 AND kv.m BETWEEN 1 AND 12 AND kv.d >= 1
      AND kv.d <= CASE
        WHEN kv.m IN (1, 3, 5, 7, 8, 10, 12) THEN 31
        WHEN kv.m IN (4, 6, 9, 11) THEN 30
        WHEN (kv.y % 4 = 0 AND kv.y % 100 <> 0) OR kv.y % 400 = 0 THEN 29
        ELSE 28
      END
  )
  SELECT va.user_id, va.dt, va.v ->> 'type', va.v ->> 'status', va.v ->> 'completed_at', va.v ->> 'reason',
         va.v ->> 'workout_name'
  FROM valid va
  WHERE va.dt >= p_from AND va.dt <= p_to
    AND va.dt >= va.week_start AND va.dt < va.week_start + 7
  ORDER BY va.user_id, va.dt, va.week_start
  OFFSET p_offset
  LIMIT least(p_limit, 1000);
END;
$fn$;

REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM anon;
REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) TO service_role;

-- Self-check: definer, pinned path, no execute for anon / authenticated.
DO $chk$
DECLARE
  v_oid oid := 'public.schedule_day_rows(uuid[], date, date, integer, integer)'::regprocedure;
BEGIN
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION 'schedule_day_rows: not SECURITY DEFINER';
  END IF;
  IF NOT coalesce((SELECT 'search_path=""' = ANY (proconfig) FROM pg_proc WHERE oid = v_oid), false) THEN
    RAISE EXCEPTION 'schedule_day_rows: search_path not pinned';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'schedule_day_rows: anon or authenticated can execute';
  END IF;
  IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'schedule_day_rows: service_role cannot execute';
  END IF;
END
$chk$;

-- Rollback (inline):
-- DROP FUNCTION IF EXISTS public.schedule_day_rows(uuid[], date, date, integer, integer);
