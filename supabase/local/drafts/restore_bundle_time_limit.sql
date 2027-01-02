-- Intent: public.restore_bundle() may run 20 s instead of the 8 s of every other statement of a signed-in user (scale phase 4a-1, second try). On the small live server an app opening waits for the disk; 8 s cut the statement off twice on 2026-12-23.
-- Destructive?: no   -- one setting of one read-only function; no table, row, policy or other function is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file
-- Linked diagnose-doc: n/a   -- speed, not a bug fix; plan docs/plans/scale4-startup-sync.md section 7

-- Postgres alone would not do it (the timer of a running statement is not set again). PostgREST does, since version 12: it
-- takes statement_timeout from the function and sets it for the transaction (db-hoisted-tx-settings, its default). Where it
-- does not, the 8 s stay and the reads follow, as today. The Edge Function waits 31 s (restore_bundle.ts BUNDLE_TIMEOUT_MS),
-- the app 120 s for the Edge Function, the way back included.
ALTER FUNCTION public.restore_bundle() SET statement_timeout = '20s';

NOTIFY pgrst, 'reload schema';

-- Reverse:
--   ALTER FUNCTION public.restore_bundle() RESET statement_timeout;
--   NOTIFY pgrst, 'reload schema';
