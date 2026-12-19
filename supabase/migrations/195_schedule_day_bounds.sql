-- Intent: public.schedule_day_bounds (OI-538 Landing 4c): per requested user with a plan row, the earliest and the latest schedule_<YYYY-MM-DD> row date over every week row the user's user_workout_plan.weeks manifest lists (future and pre_onboarding rows included: the box-wide bounds the app's rank completion rule reads, WorkoutRepository._scheduleRowBounds), and what it had to skip (week rows over the size bound; a manifest over the size bound), so the caller can refuse to count a user it cannot read in full.
-- Destructive?: no   -- one new read-only function; no table, row, column, policy or grant of an existing object is touched
-- Rollback strategy: inline   -- DROP FUNCTION IF EXISTS public.schedule_day_bounds(uuid[]); (commented at the end)
-- Linked diagnose-doc: 2026-12-01-server-on-target-and-completion-rules-4c7e1a

-- APPLY AS ONE TRANSACTION (MCP apply_migration sends the file as one statement string; psql needs
-- --single-transaction): SET LOCAL needs it, and a failed self-check must roll back the CREATE with everything else.
--
-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/schedule_day_bounds_local.sh); after review it is copied byte for byte to
-- supabase/migrations/195_schedule_day_bounds.sql (number reserved: mig/195) and applied.
--
-- Caller: _shared/schedule_completion.ts loadBounds (weekly-recalc; 4b: the rank engine and the coach rank tools).
--
-- Shape: migration 196's (public.schedule_day_rows, hermes folds H-3), so the bounds and the rows the caller reads come
-- from one set and one user's stored data cannot stall the read for the others:
--   * a week counts only when the user's own user_workout_plan.weeks (a jsonb array of 'YYYY-MM-DD' Monday strings)
--     lists its week_start; a missing plan row or a non-array manifest lists nothing;
--   * each listed week row is read by a DIRECT key lookup of its own seven days, `days -> ('schedule_' ||
--     to_char(week_start + i, 'YYYY-MM-DD'))` for i in 0..6, never by expanding its keys: for dates 0001-01-01 ..
--     9999-12-31 that is exactly "a key ^schedule_YYYY-MM-DD$ naming a real calendar day inside the row's own week"
--     (an impossible key such as schedule_2026-02-30 is never asked for). Nothing here casts user text;
--   * a day counts when its value is a JSON object; a `days` value that is not an object yields nothing;
--   * no date window and no status filter: the app's bounds read every schedule key in the box, rest, moved, dropped,
--     pre_onboarding and future rows alike;
--   * two stored-size bounds, each tested BEFORE anything reads the value (a CASE: pg_column_size reads only the stored
--     header; jsonb_typeof and @> would fetch and decompress it first): a manifest over 65536 bytes stored lists nothing
--     and is REPORTED (`manifest_skipped`), a week row over 262144 bytes stored is skipped and COUNTED
--     (`skipped_weeks`). Unlike the push reader, a silent skip is not quieter for a count: the caller treats a user with
--     either as unreadable (schedule_day_rows applies the same two bounds, so that user's rows are short too);
--   * a bounded amount of work per user (B-pass seat A F1): a manifest listing more than 260 entries (five years of
--     weeks; the app's manifest is the sorted set of the weeks it holds, the live maximum was 26) is REPORTED like an
--     oversized one (`manifest_skipped`), and week rows are found by a primary-key lookup per manifest entry, so a user
--     owning any number of unlisted rows costs nothing; an entry counts only when it is text of the exact form
--     YYYY-MM-DD naming a real date (`pg_input_is_valid`, so no cast of user text can raise), duplicates once;
--   * the cross-user guard has two legs: the join on user_id and a redundant `w.user_id = ANY (p_user_ids)`;
--   * one row per requested user who HAS a plan row (first_day / last_day null when no day counts); a user with no plan
--     row is absent. At most 100 users per call.

SET LOCAL lock_timeout = '5s';

CREATE FUNCTION public.schedule_day_bounds(
  p_user_ids uuid[]
)
RETURNS TABLE (
  user_id uuid,
  first_day date,
  last_day date,
  skipped_weeks integer,
  manifest_skipped boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
#variable_conflict use_column
BEGIN
  IF p_user_ids IS NULL THEN
    RAISE EXCEPTION 'schedule_day_bounds: null argument' USING ERRCODE = '22004';
  END IF;
  IF cardinality(p_user_ids) > 100 THEN
    RAISE EXCEPTION 'schedule_day_bounds: at most 100 users per call' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  WITH owners AS (
    SELECT p.user_id,
           CASE WHEN pg_column_size(p.weeks) > 65536 THEN true
                WHEN jsonb_typeof(p.weeks) = 'array' THEN jsonb_array_length(p.weeks) > 260
                ELSE false
           END AS too_big
    FROM public.user_workout_plan p
    WHERE p.user_id = ANY (p_user_ids)
  ),
  plans AS (
    SELECT p.user_id, p.weeks
    FROM public.user_workout_plan p
    WHERE p.user_id = ANY (p_user_ids)
      AND CASE WHEN pg_column_size(p.weeks) <= 65536 AND jsonb_typeof(p.weeks) = 'array'
               THEN jsonb_array_length(p.weeks) <= 260
               ELSE false
          END
  ),
  listed AS MATERIALIZED (
    SELECT DISTINCT pl.user_id,
           CASE WHEN e.v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND pg_input_is_valid(e.v, 'date') THEN e.v::date END AS ws
    FROM plans pl
    CROSS JOIN LATERAL jsonb_array_elements(pl.weeks) AS j(x)
    CROSS JOIN LATERAL (SELECT CASE WHEN jsonb_typeof(j.x) = 'string' THEN j.x #>> '{}' END) AS e(v)
  ),
  wk AS MATERIALIZED (
    SELECT w.user_id, w.week_start, w.days, pg_column_size(w.days) > 262144 AS too_big
    FROM listed l
    JOIN public.user_schedule_weeks w ON w.user_id = l.user_id AND w.week_start = l.ws
    WHERE l.ws IS NOT NULL
      AND w.user_id = ANY (p_user_ids)
  ),
  hit AS MATERIALIZED (
    SELECT wk.user_id, wk.week_start + g.i AS d
    FROM wk
    CROSS JOIN generate_series(0, 6) AS g(i)
    WHERE CASE WHEN wk.too_big THEN false
               ELSE jsonb_typeof(wk.days) = 'object'
                    AND jsonb_typeof(wk.days -> ('schedule_' || to_char(wk.week_start + g.i, 'YYYY-MM-DD'))) = 'object'
          END
  ),
  span AS (
    SELECT h.user_id, min(h.d) AS f, max(h.d) AS l
    FROM hit h
    GROUP BY h.user_id
  ),
  skipped AS (
    SELECT wk.user_id, count(*)::integer AS n
    FROM wk
    WHERE wk.too_big
    GROUP BY wk.user_id
  )
  SELECT o.user_id, s.f, s.l, coalesce(k.n, 0), o.too_big
  FROM owners o
  LEFT JOIN span s ON s.user_id = o.user_id
  LEFT JOIN skipped k ON k.user_id = o.user_id
  ORDER BY o.user_id;
END;
$fn$;

REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid[]) FROM anon;
REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid[]) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.schedule_day_bounds(uuid[]) TO service_role;

-- Self-check: definer, stable, pinned path, the five output columns, no execute for anon / authenticated.
DO $chk$
DECLARE
  v_oid oid := 'public.schedule_day_bounds(uuid[])'::regprocedure;
BEGIN
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION 'schedule_day_bounds: not SECURITY DEFINER';
  END IF;
  IF (SELECT provolatile FROM pg_proc WHERE oid = v_oid) <> 's' THEN
    RAISE EXCEPTION 'schedule_day_bounds: not STABLE';
  END IF;
  IF NOT coalesce((SELECT 'search_path=""' = ANY (proconfig) FROM pg_proc WHERE oid = v_oid), false) THEN
    RAISE EXCEPTION 'schedule_day_bounds: search_path not pinned';
  END IF;
  IF (SELECT proargnames[2:6] FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM ARRAY['user_id', 'first_day', 'last_day', 'skipped_weeks', 'manifest_skipped'] THEN
    RAISE EXCEPTION 'schedule_day_bounds: output columns changed';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'schedule_day_bounds: anon or authenticated can execute';
  END IF;
  IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'schedule_day_bounds: service_role cannot execute';
  END IF;
END
$chk$;

-- Rollback (inline):
-- DROP FUNCTION IF EXISTS public.schedule_day_bounds(uuid[]);
