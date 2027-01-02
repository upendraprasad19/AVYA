-- Intent: OI-530 Landing D step L5: drop user_progress.plan_json (the old plan bundle; nulled and backed up by the backup-and-null migration, no reader or writer in any app build or Edge Function since Landing D's code and the restore-user-snapshot deploy).
-- Destructive?: yes   -- drops a column; its last values live only in private.oi530_plan_json_backup
-- Rollback strategy: inline   -- reverse SQL commented at the end of this file (re-add the column, then the backup-and-null rollback)
-- Linked diagnose-doc: n/a   -- a cost cleanup, not a bug fix; plan docs/plans/oi530-landing-d-cleanup.md 3.5

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/oi530_plan_json_cleanup_local.sh). After the founder's go (with the Supabase-branch dry run or its
-- written waiver) it is copied byte for byte to its minted number, applied with MCP apply_migration (one transaction),
-- and committed with backups/applied_migrations.json and a regenerated backups/live_schema_columns.json.

SET LOCAL lock_timeout = '5s';
-- ACCESS EXCLUSIVE before the check, so no write lands between the check and the drop.
LOCK TABLE public.user_progress IN ACCESS EXCLUSIVE MODE;

DO $pre$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'AccessExclusiveLock') THEN
    RAISE EXCEPTION 'oi530: lock or timeout not in force; nothing dropped';
  END IF;
  IF EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN
    RAISE EXCEPTION 'oi530: plan_json was written again after the null; run the late-write recipe, then retry';
  END IF;
END
$pre$;

ALTER TABLE public.user_progress DROP COLUMN plan_json;

-- Rollback (inline; on the founder's go):
-- ALTER TABLE public.user_progress ADD COLUMN plan_json jsonb;
-- then the backup-and-null migration's rollback:
-- UPDATE public.user_progress p SET plan_json = b.plan_json
-- FROM (SELECT DISTINCT ON (user_id) user_id, plan_json FROM private.oi530_plan_json_backup
--       ORDER BY user_id, backed_up_at DESC) b
-- WHERE b.user_id = p.user_id;
