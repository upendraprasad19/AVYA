-- OI-632: a stand-in for pg_cron on the throwaway database in CI. It records jobs and never runs them. Not a migration.
CREATE SCHEMA cron;
CREATE TABLE cron.job (
  jobid bigserial PRIMARY KEY, schedule text, command text, nodename text DEFAULT 'localhost', nodeport int DEFAULT 5432,
  database text DEFAULT 'postgres', username text DEFAULT 'postgres', active boolean DEFAULT true, jobname text UNIQUE);
CREATE TABLE cron.job_run_details (
  jobid bigint, runid bigserial, job_pid int, database text, username text, command text, status text,
  return_message text, start_time timestamptz, end_time timestamptz);
CREATE FUNCTION cron.schedule(job_name text, schedule text, command text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO cron.job (jobname, schedule, command) VALUES ($1, $2, $3)
  ON CONFLICT (jobname) DO UPDATE SET schedule = $2, command = $3 RETURNING jobid $$;
CREATE FUNCTION cron.schedule(schedule text, command text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO cron.job (schedule, command) VALUES ($1, $2) RETURNING jobid $$;
-- The live jobs are not here, so removing or changing one that is absent is accepted, where live would refuse it.
-- A wrong job name is therefore seen by the live job (a pull request with a migration runs there too), not here.
CREATE FUNCTION cron.unschedule(job_name text) RETURNS boolean LANGUAGE sql AS $$ DELETE FROM cron.job WHERE jobname = $1; SELECT true $$;
CREATE FUNCTION cron.unschedule(job_id bigint) RETURNS boolean LANGUAGE sql AS $$ DELETE FROM cron.job WHERE jobid = $1; SELECT true $$;
CREATE FUNCTION cron.alter_job(job_id bigint, schedule text DEFAULT NULL, command text DEFAULT NULL, database text DEFAULT NULL,
  username text DEFAULT NULL, active boolean DEFAULT NULL) RETURNS void LANGUAGE sql AS $$
  UPDATE cron.job SET schedule = coalesce($2, cron.job.schedule), command = coalesce($3, cron.job.command),
    database = coalesce($4, cron.job.database), username = coalesce($5, cron.job.username), active = coalesce($6, cron.job.active)
  WHERE jobid = $1 $$;
