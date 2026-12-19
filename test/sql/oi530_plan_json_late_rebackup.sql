-- test/sql/oi530_plan_json_late_rebackup.sql
--
-- OI-530 Landing D late-write recipe (docs/plans/oi530-landing-d-cleanup.md 3.5). Reviewed OPERATOR SQL, NOT a
-- migration: sent with execute_sql on the founder's go, byte-identical to this file, ONLY if the drop migration's
-- pre-check fired (a stale tab or an old build wrote plan_json again after the backup-and-null migration). Then the
-- drop migration is run again.
--
-- One transaction, the same locks and guard as the backup-and-null migration (without the hash clause). Backs up every
-- non-null plan_json with backed_up_at = now() (the transaction's start time: one value for the whole run, never equal
-- to an earlier run's), nulls ONLY values equal to THIS run's backup rows, and counts against THIS run's rows only, so a
-- late value equal to one backed up earlier matches exactly one backup row. 0 backed up = 0 nulled = pass.
-- Then, after the COMMIT, a read-only report (the file's last statement): for each user this run backed up, the
-- cleanup gate's g1 / g2 / g3 / g4 questions against the week rows and the plan row. No repair: the late value stays in the backup and the founder decides per user (a stale tab's edit also sits in that
-- browser's local Hive and reaches the week rows when the tab reloads into the new build).
-- Rehearsed by test/sql/oi530_plan_json_cleanup_local.sh.
-- An earlier run's marker is dropped BEFORE the transaction, in its own autocommit statement (final seat F1): a DROP
-- inside the transaction would be rolled back with an aborted run and restore the earlier marker, so a report sent
-- after the abort would print the earlier run's rows. Dropped here, an aborted run leaves no marker and its report
-- errors instead. Send the WHOLE file in one execute_sql request; never run the report on its own.
DROP TABLE IF EXISTS pg_temp.oi530_recipe_run;
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
LOCK TABLE public.users IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.user_progress IN SHARE ROW EXCLUSIVE MODE;

DO $guard$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'ShareRowExclusiveLock') THEN
    RAISE EXCEPTION 'oi530 recipe: lock or timeout not in force; nothing changed';
  END IF;
END
$guard$;

-- This run's timestamp, kept for the report after the COMMIT (a session temp table survives the commit; delta seat
-- F1: a run that backs up nothing must report nothing, never an earlier run's rows).
CREATE TEMP TABLE oi530_recipe_run AS SELECT now() AS ts;

INSERT INTO private.oi530_plan_json_backup (user_id, plan_json, progress_updated_at, backed_up_at)
SELECT user_id, plan_json, updated_at, now() FROM public.user_progress WHERE plan_json IS NOT NULL;

DO $null$
DECLARE
  n_backup int;
  n_nulled int;
BEGIN
  SELECT count(*) INTO n_backup FROM private.oi530_plan_json_backup WHERE backed_up_at = now();
  UPDATE public.user_progress p SET plan_json = NULL
  FROM private.oi530_plan_json_backup b
  WHERE b.backed_up_at = now() AND b.user_id = p.user_id AND p.plan_json IS NOT DISTINCT FROM b.plan_json;
  GET DIAGNOSTICS n_nulled = ROW_COUNT;
  IF n_nulled <> n_backup OR EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN
    RAISE EXCEPTION 'oi530 recipe: % nulled for % backed up, or a value is left; rolled back', n_nulled, n_backup;
  END IF;
END
$null$;

COMMIT;

-- Report (read-only, AFTER the commit so it is the file's last statement and its rows are what execute_sql returns;
-- B-pass seat B, F2). Scope: THIS run's rows only (backed_up_at = the run's now(), kept in pg_temp.oi530_recipe_run
-- across the COMMIT), so a run that backed up nothing prints no row. If the report itself errors, the backup and the
-- null ARE committed: read private.oi530_plan_json_backup before running anything again.
-- Per late value, the g1 / g2 / g4 questions of the cleanup gate (test/sql/oi530_cleanup_gate.sql):
--   late_entries      its valid non-null schedule entries
--   week_row_missing  entries whose IST-Monday week row is absent (g1)
--   value_differs     entries whose week row lacks the key or holds a different value (g2, any updated_at)
--   plan_row_missing  the user has no plan row (g3)
--   plan_differs / window_differs / weeks_differs  the plan row's plan, string window dates, or weeks manifest differ
--                     from the late value (g4, any updated_at)
-- No repair: the founder decides per user.
WITH run AS (
  SELECT b.user_id, b.plan_json AS v, b.backed_up_at
  FROM private.oi530_plan_json_backup b
  WHERE b.backed_up_at = (SELECT ts FROM pg_temp.oi530_recipe_run)
),
raw AS (
  SELECT run.user_id, e.key, e.value,
         CASE WHEN e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(e.key, 10), 'date')
              THEN substr(e.key, 10)::date END AS d
  FROM run CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(run.v -> 'schedules') = 'object'
                                              THEN run.v -> 'schedules' ELSE '{}'::jsonb END) e
),
ve AS (
  SELECT user_id, key, value, d - (extract(isodow FROM d)::int - 1) AS monday
  FROM raw WHERE d IS NOT NULL AND value <> 'null'::jsonb
)
SELECT run.user_id,
       (SELECT count(*) FROM ve WHERE ve.user_id = run.user_id) AS late_entries,
       (SELECT count(*) FROM ve WHERE ve.user_id = run.user_id
          AND NOT EXISTS (SELECT 1 FROM public.user_schedule_weeks w
                          WHERE w.user_id = ve.user_id AND w.week_start = ve.monday)) AS week_row_missing,
       (SELECT count(*) FROM ve JOIN public.user_schedule_weeks w ON w.user_id = ve.user_id AND w.week_start = ve.monday
          WHERE ve.user_id = run.user_id AND (w.days -> ve.key) IS DISTINCT FROM ve.value) AS value_differs,
       pr.user_id IS NULL AS plan_row_missing,
       pr.user_id IS NOT NULL AND pr.plan IS DISTINCT FROM run.v -> 'plan' AS plan_differs,
       pr.user_id IS NOT NULL
         AND (pr.plan_start_date IS DISTINCT FROM
                (CASE WHEN jsonb_typeof(run.v -> 'plan_start_date') = 'string' THEN run.v ->> 'plan_start_date' END)
              OR pr.plan_end_date IS DISTINCT FROM
                (CASE WHEN jsonb_typeof(run.v -> 'plan_end_date') = 'string' THEN run.v ->> 'plan_end_date' END))
         AS window_differs,
       pr.user_id IS NOT NULL
         AND pr.weeks IS DISTINCT FROM
             COALESCE((SELECT jsonb_agg(m ORDER BY m) FROM (
               SELECT DISTINCT to_char(ve.monday, 'YYYY-MM-DD') AS m FROM ve WHERE ve.user_id = run.user_id) x),
               '[]'::jsonb) AS weeks_differs,
       run.backed_up_at
FROM run LEFT JOIN public.user_workout_plan pr ON pr.user_id = run.user_id
ORDER BY run.user_id;
