-- Intent: Add user_profile.goal_changed_at (timestamptz, NULL): the instant the user last changed their goal, so that a new phone and the Progress Review's safety check start the weight trend there (AS6d-2, OI-306).
-- Destructive?: no   -- one ADD COLUMN IF NOT EXISTS, NULLABLE, NO DEFAULT. No row is rewritten, nothing is dropped.
-- Rollback strategy: inline   -- reverse DDL is at the end of this file (revert the client and progress-review first)
-- Linked diagnose-doc: n/a

-- ---------------------------------------------------------------------
-- Plan docs/plans/athlete-state-as6d2-goal-stamp-sync.md, D1.
--
-- Writer: the client profile push (sync_profile.dart, goalStampPushEntry), while
-- enable_goal_change_stamp is on (off everywhere today). Readers: both merges of
-- the row on the client (the later of two instants wins) and progress-review.
-- NULL = not known. The restore (restore_bundle(), restore-user-snapshot) hands
-- the whole row to its owner, so it needs no new version.
--
-- No CHECK: the client sends an instant it could read itself, and a value it
-- refuses is not sent. RLS on user_profile is by row and the grants are on the
-- table, so no policy and no grant changes.
--
-- DEPLOY ORDERING: apply BEFORE the client merges and before progress-review is
-- deployed. PostgREST refuses the WHOLE request for a column it does not know.
-- ---------------------------------------------------------------------

-- Never queue behind a long lock on a hot table (the same guard as 179, 180).
SET lock_timeout = '5s';

ALTER TABLE public.user_profile
  ADD COLUMN IF NOT EXISTS goal_changed_at timestamptz;

RESET lock_timeout;

COMMENT ON COLUMN public.user_profile.goal_changed_at IS
  'AS6d-2: when the user last changed primary_goal, as the phone that changed it saw it. NULL = not known. The weight trend starts again on that IST day.';

-- Rollback (revert the client and progress-review first):
--   ALTER TABLE public.user_profile
--     DROP COLUMN IF EXISTS goal_changed_at;  (the comment goes with it)
