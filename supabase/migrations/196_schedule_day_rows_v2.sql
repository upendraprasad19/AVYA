-- Intent: public.schedule_day_rows re-created (OI-538 Landing 4a hermes folds H-2a, H-3): the same day rows as migration 194 (the schedule_<YYYY-MM-DD> rows of every week row whose IST Monday the user's user_workout_plan.weeks manifest lists), plus each row's template_id, read by a direct key lookup per requested day instead of expanding every key, and a week row whose stored days value is over 256 KB is skipped.
-- Destructive?: yes   -- by the header's literal rule: it DROPs migration 194's function (no caller: the deployed jobs do not call it; the new handlers ship after this); no table, row, column or policy is touched. The dry run is the local replica of the Supabase image (test/sql/schedule_day_rows_v2_local.sh, as for 194); the sign-off is the founder's standing authorisation of 2026-12-01 for this initiative's applies
-- Rollback strategy: inline   -- (commented at the end) DROP this function, then re-run supabase/migrations/194_schedule_day_rows.sql
-- Linked diagnose-doc: 2026-12-01-server-pushes-follow-the-week-strip-85e99f

-- APPLY AS ONE TRANSACTION (MCP apply_migration sends the file as one statement string; psql needs
-- --single-transaction): SET LOCAL needs it, and a failed self-check must roll back the DROP with everything else.
--
-- Reviewed and rehearsed as this draft (test/sql/schedule_day_rows_v2_local.sh, which applies 194 first, as live);
-- copied byte for byte to supabase/migrations/196_schedule_day_rows_v2.sql (number reserved: mig/196) for the apply.
--
-- Why a new body (hermes seat A1, plan "Hermes folds" H-3): 194 expanded every key of every listed week row with
-- jsonb_each, so one user who stores a very large days value made the read slow or fail for the whole chunk. Here each
-- requested day is looked up by its own key, `days -> ('schedule_' || to_char(d, 'YYYY-MM-DD'))`, only in the listed
-- week rows whose own week holds that day. For dates 0001-01-01 .. 9999-12-31 (the callers pass IST dates of this
-- century) that is exactly 194's key set: a key 194 accepted (the regex ^schedule_[0-9]{4}-[0-9]{2}-[0-9]{2}$, a real
-- calendar date, inside the row's own week, inside [p_from, p_to]) is the to_char text of a real date in that range.
-- Each size bound is tested BEFORE anything reads the value (a CASE: pg_column_size reads only the stored header;
-- jsonb_typeof would fetch and decompress it first), and the looked-up day value is computed once (`hit` is
-- MATERIALIZED, so the six ->> and the type test do not repeat the lookup). Nothing here casts user text, so no
-- user's data can raise the statement, and a user's cost is bounded by two size bounds: a user_workout_plan row whose
-- weeks manifest is over 65536 bytes stored lists nothing (live max 26 entries, about 300 bytes; the manifest is
-- user-written with no CHECK, migration 192, and `@>` scans it once per candidate week row), and a week row whose
-- stored days value is over 262144 bytes (live max 14 940 over 156 rows, 2026-12-01) is skipped; then at most 76 listed
-- rows in a 70-day span, 7 lookups each. A skipped manifest or week reads absent, which the callers read as "not
-- planned" (quieter). The bounds are on the STORED (possibly compressed) size, not the detoast cost of a very
-- compressible value.
--
-- template_id (hermes seats B1 / C2, H-2a): the day row's own `template_id` (the app's `tmpl_<uuid>` key, carried
-- verbatim in the week row); the callers drop a day whose template is soft-deleted, as the app's isGhostScheduleEntry.
--
-- Unchanged from 194: listed weeks only (a missing plan row lists nothing; a non-array manifest lists nothing); weeks
-- whose Monday is in [date_trunc('week', p_from), p_to]; a non-object days or day value yields nothing; ORDER BY
-- user_id, day, week_start (a total order; with two overlapping listed rows the later week comes last, as the app's
-- restore merges listed weeks in week_start order); <= 100 users, 1..70 days, pages <= 1000; SECURITY DEFINER with an
-- empty search_path, service_role only (the grants are restated after the CREATE: a new function takes the schema's
-- default grants to anon and authenticated).

SET LOCAL lock_timeout = '5s';

DROP FUNCTION IF EXISTS public.schedule_day_rows(uuid[], date, date, integer, integer);

CREATE FUNCTION public.schedule_day_rows(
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
  workout_name text,
  template_id text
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
      AND CASE WHEN pg_column_size(p.weeks) <= 65536 THEN jsonb_typeof(p.weeks) = 'array' ELSE false END
  ),
  wk AS (
    SELECT w.user_id, w.week_start, w.days
    FROM public.user_schedule_weeks w
    JOIN plans pl ON pl.user_id = w.user_id
    WHERE w.user_id = ANY (p_user_ids)
      AND w.week_start >= date_trunc('week', p_from::timestamp)::date
      AND w.week_start <= p_to
      AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))
      AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END
  ),
  span AS (
    SELECT g::date AS d
    FROM generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g
  ),
  hit AS MATERIALIZED (
    SELECT wk.user_id, wk.week_start, s.d,
           wk.days -> ('schedule_' || to_char(s.d, 'YYYY-MM-DD')) AS v
    FROM wk
    JOIN span s ON s.d >= wk.week_start AND s.d < wk.week_start + 7
  )
  SELECT h.user_id, h.d, h.v ->> 'type', h.v ->> 'status', h.v ->> 'completed_at', h.v ->> 'reason',
         h.v ->> 'workout_name', h.v ->> 'template_id'
  FROM hit h
  WHERE jsonb_typeof(h.v) = 'object'
  ORDER BY h.user_id, h.d, h.week_start
  OFFSET p_offset
  LIMIT least(p_limit, 1000);
END;
$fn$;

REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM anon;
REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.schedule_day_rows(uuid[], date, date, integer, integer) TO service_role;

-- Self-check: definer, stable, pinned path, the eight output columns, no execute for anon / authenticated.
DO $chk$
DECLARE
  v_oid oid := 'public.schedule_day_rows(uuid[], date, date, integer, integer)'::regprocedure;
BEGIN
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION 'schedule_day_rows: not SECURITY DEFINER';
  END IF;
  IF (SELECT provolatile FROM pg_proc WHERE oid = v_oid) <> 's' THEN
    RAISE EXCEPTION 'schedule_day_rows: not STABLE';
  END IF;
  IF NOT coalesce((SELECT 'search_path=""' = ANY (proconfig) FROM pg_proc WHERE oid = v_oid), false) THEN
    RAISE EXCEPTION 'schedule_day_rows: search_path not pinned';
  END IF;
  IF (SELECT proargnames[6:13] FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM ARRAY['user_id', 'day', 'type', 'status', 'completed_at', 'reason', 'workout_name', 'template_id'] THEN
    RAISE EXCEPTION 'schedule_day_rows: output columns changed';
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
-- then re-run supabase/migrations/194_schedule_day_rows.sql as one transaction (its CREATE, grants and self-check).
