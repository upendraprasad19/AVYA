-- Intent: AS1c session changes (OI-718): public.user_session_changes, one row per Active Workout session, holding the facts of what the user changed in it (planned list, final list), so the record survives a reinstall.
-- Destructive?: no   -- one new table with its policies and one trigger; no existing table, row, column, function or grant is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file; stop the client first with disable_session_changes_sync or a build without the push
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/athlete-state-as1c-session-changes-sync.md section D1

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/user_session_changes_local.sh); after the founder's go it is copied byte for byte to its minted number.

-- ONE block, so the lock cap holds however the file is applied: the FK takes a SHARE ROW EXCLUSIVE lock on public.users
-- while the constraint is added; give up after 5 s instead of queueing app queries behind it. Any failure rolls the
-- whole file back, so a failed apply can be retried; after a successful one a second apply is refused. A plain CREATE
-- TABLE: a table of this name that already exists is an error, never silently accepted.
DO $mig$
DECLARE
  p text;
BEGIN
  SET LOCAL lock_timeout = '5s';

  -- 1. The table. `payload` is one session map exactly as the device stores it (lib/features/train/services/
  --    session_changes.dart); `session_date` is the IST day in the device's key; `shape_version` is the day value's `v`.
  --    `created_at` is the server's receipt time: the client never sends it.
  --    IS NOT DISTINCT FROM, not `=`: a payload with no `id` gives NULL, and a CHECK passes on NULL.
  CREATE TABLE public.user_session_changes (
    user_id       uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    id            uuid        NOT NULL,
    session_date  date        NOT NULL,
    shape_version smallint    NOT NULL,
    payload       jsonb       NOT NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, id),
    CONSTRAINT user_session_changes_shape_version_check CHECK (shape_version >= 1),
    CONSTRAINT user_session_changes_payload_check CHECK (
      jsonb_typeof(payload) = 'object' AND (payload->>'id') IS NOT DISTINCT FROM id::text),
    CONSTRAINT user_session_changes_payload_size_check CHECK (octet_length(payload::text) <= 65536)
  );

  -- 2. Own rows only: select, insert, update. No delete policy and no delete privilege: the app never deletes a session;
  --    account deletion does, through the FK cascade.
  ALTER TABLE public.user_session_changes ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_session_changes FROM PUBLIC;
  REVOKE ALL ON TABLE public.user_session_changes FROM anon;
  REVOKE ALL ON TABLE public.user_session_changes FROM authenticated;
  GRANT SELECT, INSERT, UPDATE ON TABLE public.user_session_changes TO authenticated;

  CREATE POLICY user_session_changes_select_own ON public.user_session_changes
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  CREATE POLICY user_session_changes_insert_own ON public.user_session_changes
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  CREATE POLICY user_session_changes_update_own ON public.user_session_changes
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

  -- 3. A re-sent identical row writes nothing (the built-in trigger function migration 149 uses on the other synced
  --    tables).
  CREATE TRIGGER trg_suppress_redundant_updates
    BEFORE UPDATE ON public.user_session_changes
    FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();

  -- 4. The one part that depends on the project and not on this file: the default privileges a new table receives.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_session_changes', p) THEN
      RAISE EXCEPTION 'user_session_changes: anon holds %', p;
    END IF;
    IF has_table_privilege('authenticated', 'public.user_session_changes', p)
       <> (p IN ('SELECT', 'INSERT', 'UPDATE')) THEN
      RAISE EXCEPTION 'user_session_changes: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
END
$mig$;

-- Rollback (commented):
-- DROP TABLE public.user_session_changes;
