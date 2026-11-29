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
-- Then a read-only report: for each user this run backed up, whether the week rows hold the late value's keys. No
-- repair: the late value stays in the backup and the founder decides per user (a stale tab's edit also sits in that
-- browser's local Hive and reaches the week rows when the tab reloads into the new build).
-- Rehearsed by test/sql/oi530_plan_json_cleanup_local.sh.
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

-- Report (read-only): per late value, its valid non-null entries and how many the week rows lack or hold differently.
SELECT b.user_id,
       count(*) AS late_entries,
       count(*) FILTER (WHERE w.user_id IS NULL) AS week_row_missing,
       count(*) FILTER (WHERE w.user_id IS NOT NULL AND (w.days -> e.key) IS DISTINCT FROM e.value) AS value_differs
FROM private.oi530_plan_json_backup b
CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(b.plan_json -> 'schedules') = 'object'
                                   THEN b.plan_json -> 'schedules' ELSE '{}'::jsonb END) e
LEFT JOIN public.user_schedule_weeks w
  ON w.user_id = b.user_id
 AND w.week_start = (CASE WHEN e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(e.key, 10), 'date')
                          THEN substr(e.key, 10)::date - (extract(isodow FROM substr(e.key, 10)::date)::int - 1) END)
WHERE b.backed_up_at = now()
  AND e.key ~ '^schedule_\d{4}-\d{2}-\d{2}$' AND pg_input_is_valid(substr(e.key, 10), 'date')
  AND e.value <> 'null'::jsonb
GROUP BY b.user_id
ORDER BY b.user_id;

COMMIT;
