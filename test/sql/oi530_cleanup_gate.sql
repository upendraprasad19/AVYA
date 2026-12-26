-- test/sql/oi530_cleanup_gate.sql
--
-- OI-530 Landing D cleanup gate (docs/plans/oi530-landing-d-cleanup.md 3.4, live steps L0 and L3). READ-ONLY. Answers:
-- does nulling user_progress.plan_json lose anything the week rows do not hold?
--
--   h_unchanged  the bundle-set hash H of every non-null plan_json equals the H recorded on 2026-11-29 10:07 IST, when
--                the Landing C check re-ran with every count 0 (every bundle equal to the backfilled rows). TRUE = no
--                bundle changed since: PASS, whatever the g columns say (a week a new build re-pushed later is newer
--                by design). FALSE = some bundle changed: then every g column must be 0 (g3 may be non-zero only for
--                a bundle of a user with no device on the new build; the top-up fills those), anything else = stop.
--   g1_entry_without_week_row   a valid non-null bundle entry of a user WITH a plan row whose IST-Monday week row is absent
--   g2_frozen_week_differs      a bundle entry whose week row is still at T0 (never re-sent by a new build) and differs
--   g3_bundle_without_plan_row  a qualifying bundle with no plan row
--   g4_plan_row_at_t0_differs   a plan row still at T0 whose plan, string window dates or weeks differ from the bundle
--   g2b_newer_week_differs      INFORMATIONAL, never pass/fail: (user, week) pairs whose week row is newer than T0 and
--                               holds a value different from the bundle's (a new-build-then-old-build interleave)
-- plus counts: bundles, entries, week rows newer than T0, users with any week row newer than T0.
--
-- T0 = 2026-11-29 03:49:19.856113+00, the backfill transaction's now() on every backfilled row. Migration 192's touch
-- triggers drop an identical re-send (no write, updated_at kept), so a row still at T0 has received nothing different.
-- Date casts happen only inside a CASE that has already validated the key.
WITH params AS (
  SELECT '2026-11-29 03:49:19.856113+00'::timestamptz AS t0, 'd7d7dc6348f249f49cd79b3f7123c8f4'::text AS h
),
q AS (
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
expected_manifest AS (
  SELECT q.user_id,
         COALESCE((SELECT jsonb_agg(m ORDER BY m) FROM (
           SELECT DISTINCT to_char(ve.monday, 'YYYY-MM-DD') AS m FROM ve WHERE ve.user_id = q.user_id) x),
           '[]'::jsonb) AS weeks
  FROM q
)
SELECT
  (SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ',' ORDER BY user_id))
     FROM public.user_progress WHERE plan_json IS NOT NULL)
    IS NOT DISTINCT FROM (SELECT h FROM params) AS h_unchanged,
  (SELECT count(*) FROM ve
     WHERE EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = ve.user_id)
       AND NOT EXISTS (SELECT 1 FROM public.user_schedule_weeks w
                       WHERE w.user_id = ve.user_id AND w.week_start = ve.monday)) AS g1_entry_without_week_row,
  (SELECT count(*) FROM ve
     JOIN public.user_schedule_weeks w ON w.user_id = ve.user_id AND w.week_start = ve.monday
     WHERE w.updated_at = (SELECT t0 FROM params)
       AND (w.days -> ve.key) IS DISTINCT FROM ve.value) AS g2_frozen_week_differs,
  (SELECT count(*) FROM q
     WHERE NOT EXISTS (SELECT 1 FROM public.user_workout_plan pr WHERE pr.user_id = q.user_id)) AS g3_bundle_without_plan_row,
  (SELECT count(*) FROM q
     JOIN public.user_workout_plan pr ON pr.user_id = q.user_id
     JOIN expected_manifest em ON em.user_id = q.user_id
     WHERE pr.updated_at = (SELECT t0 FROM params)
       AND (pr.plan IS DISTINCT FROM q.b -> 'plan'
            OR pr.plan_start_date IS DISTINCT FROM
                 (CASE WHEN jsonb_typeof(q.b -> 'plan_start_date') = 'string' THEN q.b ->> 'plan_start_date' END)
            OR pr.plan_end_date IS DISTINCT FROM
                 (CASE WHEN jsonb_typeof(q.b -> 'plan_end_date') = 'string' THEN q.b ->> 'plan_end_date' END)
            OR pr.weeks IS DISTINCT FROM em.weeks)) AS g4_plan_row_at_t0_differs,
  (SELECT count(*) FROM (
     SELECT DISTINCT ve.user_id, ve.monday FROM ve
     JOIN public.user_schedule_weeks w ON w.user_id = ve.user_id AND w.week_start = ve.monday
     WHERE w.updated_at > (SELECT t0 FROM params)
       AND (w.days -> ve.key) IS DISTINCT FROM ve.value) x) AS g2b_newer_week_differs,
  (SELECT count(*) FROM q) AS n_bundles,
  (SELECT count(*) FROM ve) AS n_bundle_entries,
  (SELECT count(*) FROM public.user_schedule_weeks WHERE updated_at > (SELECT t0 FROM params)) AS n_week_rows_after_t0,
  (SELECT count(DISTINCT user_id) FROM public.user_schedule_weeks
     WHERE updated_at > (SELECT t0 FROM params)) AS n_users_after_t0;
