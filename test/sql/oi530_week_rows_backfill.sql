-- test/sql/oi530_week_rows_backfill.sql
--
-- OI-530 Landing C step C1 (docs/plans/oi530-landing-c-flip.md section 2): fill user_schedule_weeks and
-- user_workout_plan (migration 192) from each user's user_progress.plan_json bundle, so a build that reads only the week
-- rows restores the same schedule. Reviewed OPERATOR SQL, NOT a migration (round 3 P1-1): it changes data only and is
-- sent on the founder's go with execute_sql byte-identical to this committed file (sha256 of the sent text = sha256 of
-- this file). Rehearsed by test/sql/oi530_backfill_local.sh (local docker only). Verified right after the apply, before
-- the merge, by test/sql/oi530_week_rows_backfill_check.sql (every count 0).
--
-- One transaction: a precondition (both tables empty), the two inserts, a postcondition (one plan row per qualifying
-- bundle). Any failure rolls the whole file back. A qualifying bundle = plan_json.schedules is a JSON object AND
-- plan_json.plan is present and not JSON null (the push sent a bundle only with a non-null current_plan).
-- Re-backfill (ONLY before the merge, while no device pushes week rows; plan section 5 step 3):
--   DELETE FROM public.user_schedule_weeks; DELETE FROM public.user_workout_plan;  then this file again.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $pre$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_schedule_weeks) OR EXISTS (SELECT 1 FROM public.user_workout_plan) THEN
    RAISE EXCEPTION 'oi530 backfill: user_schedule_weeks or user_workout_plan is not empty; nothing was written';
  END IF;
END
$pre$;

-- user_schedule_weeks: one row per (user, IST Monday) from each bundle's schedules object.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1),
       jsonb_object_agg(e.key, e.value)
FROM public.user_progress p
CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                                   THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) e
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
  AND e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$'
  AND pg_input_is_valid(substr(e.key, 10), 'date')
  AND e.value <> 'null'::jsonb
GROUP BY p.user_id, substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1)
ON CONFLICT (user_id, week_start) DO NOTHING;

-- user_workout_plan: one row per bundle; weeks = its sorted, distinct week starts as 'YYYY-MM-DD' strings. The window
-- dates are copied only when they are JSON strings (the push reads them as String, anything else as null; B-pass seat B
-- finding 3: `->>` would turn a number or an object into text).
INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
SELECT p.user_id, p.plan_json -> 'plan',
       CASE WHEN jsonb_typeof(p.plan_json -> 'plan_start_date') = 'string' THEN p.plan_json ->> 'plan_start_date' END,
       CASE WHEN jsonb_typeof(p.plan_json -> 'plan_end_date') = 'string' THEN p.plan_json ->> 'plan_end_date' END,
       COALESCE((SELECT jsonb_agg(w ORDER BY w) FROM (
         SELECT DISTINCT to_char(substr(k, 10)::date - (extract(isodow FROM substr(k, 10)::date)::int - 1),
                                 'YYYY-MM-DD') AS w
         FROM jsonb_each(CASE WHEN jsonb_typeof(p.plan_json -> 'schedules') = 'object'
                             THEN p.plan_json -> 'schedules' ELSE '{}'::jsonb END) s(k, v)
         WHERE k ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(k, 10), 'date')
           AND v <> 'null'::jsonb) x), '[]'::jsonb)
FROM public.user_progress p
WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
  AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb
ON CONFLICT (user_id) DO NOTHING;

DO $post$
DECLARE
  n_plan_rows int;
  n_bundles int;
BEGIN
  SELECT count(*) INTO n_plan_rows FROM public.user_workout_plan;
  SELECT count(*) INTO n_bundles FROM public.user_progress p
  WHERE jsonb_typeof(p.plan_json -> 'schedules') = 'object'
    AND p.plan_json -> 'plan' IS NOT NULL AND p.plan_json -> 'plan' <> 'null'::jsonb;
  IF n_plan_rows <> n_bundles THEN
    RAISE EXCEPTION 'oi530 backfill: % plan rows for % qualifying bundles; rolled back', n_plan_rows, n_bundles;
  END IF;
END
$post$;

COMMIT;
