-- Intent: OI-530 Landing D step L3: copy every non-null user_progress.plan_json (the old plan bundle, no reader or writer in an app build since Landing C) into private.oi530_plan_json_backup, then null the column, in one locked transaction that re-checks the cleanup gate's bundle-set hash.
-- Destructive?: yes   -- nulls user_progress.plan_json on every row; the values survive only in the private backup table
-- Rollback strategy: inline   -- reverse SQL commented at the end of this file (restores the latest backup value per user)
-- Linked diagnose-doc: n/a   -- a cost cleanup, not a bug fix; plan docs/plans/oi530-landing-d-cleanup.md 3.5

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/oi530_plan_json_cleanup_local.sh). After the founder's go (with the Supabase-branch dry run or its
-- written waiver, `Destructive?: yes`) it is copied byte for byte to its minted number and applied with MCP
-- apply_migration, which runs the file as one transaction.
--
-- The H literal below is the bundle-set hash the cleanup gate (test/sql/oi530_cleanup_gate.sql) passed on. If the
-- gate passes on a NEW hash, this literal is updated and the changed draft gets a delta review before the mint.

-- Give up after 5 s instead of queueing app writes behind the locks. Transaction-local.
SET LOCAL lock_timeout = '5s';
-- Locks up front, users then user_progress: the new FK takes SHARE ROW EXCLUSIVE on users anyway. This bounds a
-- deadlock with a client writing both (deadlock_timeout, lock_timeout); it does not prevent one, and an aborted run
-- changes nothing. SHARE ROW EXCLUSIVE blocks every write and still allows reads.
LOCK TABLE public.users IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.user_progress IN SHARE ROW EXCLUSIVE MODE;

-- Guard: the lock and the timeout are in force (one transaction), and no bundle changed since the gate passed.
DO $guard$
BEGIN
  IF current_setting('lock_timeout') <> '5s'
     OR NOT EXISTS (SELECT 1 FROM pg_locks WHERE pid = pg_backend_pid() AND granted
                    AND relation = 'public.user_progress'::regclass AND mode = 'ShareRowExclusiveLock')
     OR (SELECT md5(string_agg(user_id::text || ':' || md5(plan_json::text), ',' ORDER BY user_id))
           FROM public.user_progress WHERE plan_json IS NOT NULL) IS DISTINCT FROM 'd7d7dc6348f249f49cd79b3f7123c8f4' THEN
    RAISE EXCEPTION 'oi530: lock, timeout or bundle hash not as gated; nothing changed';
  END IF;
END
$guard$;

-- The backup: private schema (no USAGE for anon / authenticated / service_role; no default ACL there), RLS on and
-- every grant revoked as defence in depth. The FK makes an account deletion remove the user's backup rows (DPDP 17).
-- The key (user_id, backed_up_at) lets the late-write recipe add a newer row for the same user.
CREATE TABLE private.oi530_plan_json_backup (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  plan_json jsonb NOT NULL,
  progress_updated_at timestamptz,
  backed_up_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, backed_up_at)
);
ALTER TABLE private.oi530_plan_json_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.oi530_plan_json_backup FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO private.oi530_plan_json_backup (user_id, plan_json, progress_updated_at)
SELECT user_id, plan_json, updated_at FROM public.user_progress WHERE plan_json IS NOT NULL;

-- The null, JOINED to the backup on an equal value and counted: it can only null a value the backup holds byte-equal.
DO $null$
DECLARE
  n_backup int;
  n_nulled int;
BEGIN
  SELECT count(*) INTO n_backup FROM private.oi530_plan_json_backup;
  UPDATE public.user_progress p SET plan_json = NULL
  FROM private.oi530_plan_json_backup b
  WHERE b.user_id = p.user_id AND p.plan_json IS NOT DISTINCT FROM b.plan_json;
  GET DIAGNOSTICS n_nulled = ROW_COUNT;
  IF n_nulled <> n_backup OR EXISTS (SELECT 1 FROM public.user_progress WHERE plan_json IS NOT NULL) THEN
    RAISE EXCEPTION 'oi530: % nulled for % backed up, or a value is left; rolled back', n_nulled, n_backup;
  END IF;
END
$null$;

-- Rollback (inline; on the founder's go, while the backup table exists):
-- UPDATE public.user_progress p SET plan_json = b.plan_json
-- FROM (SELECT DISTINCT ON (user_id) user_id, plan_json FROM private.oi530_plan_json_backup
--       ORDER BY user_id, backed_up_at DESC) b
-- WHERE b.user_id = p.user_id;
