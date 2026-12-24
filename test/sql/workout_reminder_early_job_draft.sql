-- Intent: Ask every quarter of an hour whether somebody is due for the workout reminder about 30 minutes before the
--   usual training time, and only then call `workout-window-closing` with the body {"mode": "early"} (AS7, OI-708,
--   docs/plans/athlete-state-as7-switch-on.md). The rule and the pick are migration 220's.
-- Destructive?: no   -- adds one cron.job row; no schema change, no row rewrite
-- Rollback strategy: inline   -- one commented cron.unschedule at the end of the file
-- Linked diagnose-doc: n/a   -- a feature, OI-708
--
-- A quarter with nobody due costs one query and no request. `workout_reminder_due` answers a little too widely (it does
-- not know who has the morning message); the function claims each user before the push and has the last word.
-- With DISABLE_WORKOUT_REMINDER_TIMING set, and on every version before the switch-on, the function answers `disabled`.
-- Idempotency: `cron.schedule(jobname, ...)` upserts by job name (pg_cron 1.6.4), so a re-apply rewrites the same job.
-- Auth and the literal URL as in 131, the 120 s timeout as in 188.

SELECT cron.schedule(
  'workout_reminder_early',
  '*/15 * * * *',
  $job$
  SELECT net.http_post(
    url := 'https://dedsavbjuwgarrhphgnl.supabase.co/functions/v1/workout-window-closing',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || private.cron_get_secret()
    ),
    body := '{"mode": "early"}'::jsonb,
    timeout_milliseconds := 120000
  )
  WHERE EXISTS (SELECT 1 FROM public.workout_reminder_due(0, 1));
  $job$
);

-- Verify (manual):
--   SELECT jobid, jobname, schedule, active FROM cron.job WHERE jobname = 'workout_reminder_early';
--   -- after a quarter in which somebody is due:
--   SELECT status, http_status, error_summary, started_at FROM public.cron_call_log
--     WHERE function_name = 'workout-window-closing' ORDER BY started_at DESC LIMIT 3;

-- ── Rollback (inline) ──────────────────────────────────────────────────────
-- Set DISABLE_WORKOUT_REMINDER_TIMING first: without this job and with the reminder on, whoever trains after 21:00
-- gets no reminder at all.
-- SELECT cron.unschedule(<the job name scheduled above>);
-- Unquoted on purpose (Gate 31 raw-scans migration files; OI-193, the 131 note).
