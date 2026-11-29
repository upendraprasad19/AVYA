-- test/sql/oi530_week_rows_backfill_check.sql
--
-- OI-530 Landing C step C1 check (docs/plans/oi530-landing-c-flip.md section 2): run right after
-- test/sql/oi530_week_rows_backfill.sql, BEFORE the merge, and only then (after the merge the bundle is frozen while
-- week rows keep changing, so value equality means nothing). READ-ONLY. Every c* column must be 0:
--   c1_bundle_to_weeks  bundle keys missing from, or with a different value in, their week row
--   c2_weeks_to_bundle  week-row keys that are not valid non-null keys of that user's qualifying bundle, plus week rows
--                       with no keys at all
--   c3_plan_rows        plan rows whose plan / plan_start_date / plan_end_date (IS DISTINCT FROM: the dates can be
--                       NULL; a non-string bundle date is expected as NULL) or weeks differ from the bundle's, plan
--                       rows of a user with no qualifying bundle, and qualifying bundles with no plan row
--   c4_week_shape       week rows whose week_start is not a Monday, or that hold a valid key of another week
-- plus the row counts (qualifying bundles, valid bundle entries, week rows, plan rows).
-- Date casts happen only inside a CASE that has already validated the key, so no evaluation order can cast a bad key.
WITH q AS (
  SELECT p.user_id, p.plan_json AS b
  FROM public.user_progress p
  WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
    AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
),
raw AS (
  SELECT q.user_id, e.key, e.value,
         CASE WHEN e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(e.key, 10), 'date')
              THEN substr(e.key, 10)::date END AS d
  FROM q CROSS JOIN LATERAL jsonb_each(q.b -> 'schedules') e
),
ve AS (
  SELECT user_id, key, value, d - (extract(isodow FROM d)::int - 1) AS monday
  FROM raw WHERE d IS NOT NULL AND value <> 'null'::jsonb
),
wk AS (
  SELECT w.user_id, w.week_start, k.key, k.value,
         CASE WHEN k.key ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(k.key, 10), 'date')
              THEN substr(k.key, 10)::date END AS d
  FROM public.user_schedule_weeks w CROSS JOIN LATERAL jsonb_each(w.days) k
),
expected_manifest AS (
  SELECT q.user_id,
         COALESCE((SELECT jsonb_agg(m ORDER BY m) FROM (
           SELECT DISTINCT to_char(ve.monday, 'YYYY-MM-DD') AS m FROM ve WHERE ve.user_id = q.user_id) x),
           '[]'::jsonb) AS weeks
  FROM q
)
SELECT
  (SELECT count(*) FROM ve
     LEFT JOIN public.user_schedule_weeks w ON w.user_id = ve.user_id AND w.week_start = ve.monday
     WHERE w.user_id IS NULL OR (w.days -> ve.key) IS DISTINCT FROM ve.value) AS c1_bundle_to_weeks,
  (SELECT count(*) FROM wk
     WHERE NOT EXISTS (SELECT 1 FROM ve WHERE ve.user_id = wk.user_id AND ve.key = wk.key))
  + (SELECT count(*) FROM public.user_schedule_weeks w WHERE w.days = '{}'::jsonb) AS c2_weeks_to_bundle,
  (SELECT count(*) FROM q
     LEFT JOIN public.user_workout_plan pr ON pr.user_id = q.user_id
     JOIN expected_manifest em ON em.user_id = q.user_id
     WHERE pr.user_id IS NULL
        OR pr.plan IS DISTINCT FROM q.b -> 'plan'
        OR pr.plan_start_date IS DISTINCT FROM
             (CASE WHEN jsonb_typeof(q.b -> 'plan_start_date') = 'string' THEN q.b ->> 'plan_start_date' END)
        OR pr.plan_end_date IS DISTINCT FROM
             (CASE WHEN jsonb_typeof(q.b -> 'plan_end_date') = 'string' THEN q.b ->> 'plan_end_date' END)
        OR pr.weeks IS DISTINCT FROM em.weeks)
  + (SELECT count(*) FROM public.user_workout_plan pr
       WHERE NOT EXISTS (SELECT 1 FROM q WHERE q.user_id = pr.user_id)) AS c3_plan_rows,
  (SELECT count(*) FROM public.user_schedule_weeks w WHERE extract(isodow FROM w.week_start) <> 1)
  + (SELECT count(*) FROM wk
       WHERE wk.d IS NOT NULL AND wk.d - (extract(isodow FROM wk.d)::int - 1) <> wk.week_start) AS c4_week_shape,
  (SELECT count(*) FROM q) AS n_bundles,
  (SELECT count(*) FROM ve) AS n_bundle_entries,
  (SELECT count(*) FROM public.user_schedule_weeks) AS n_week_rows,
  (SELECT count(*) FROM public.user_workout_plan) AS n_plan_rows;
