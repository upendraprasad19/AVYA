-- Intent: Add user_profile.burn_correction_pct (integer, -20 to 20, NULL) and burn_correction_basis (text, NULL): how far this user's burn lies from the calorie formula, as they accepted it, and the answers it was learned on (AS4a-3, OI-706), so that every device plans with it.
-- Destructive?: no   -- two ADD COLUMN IF NOT EXISTS, NULLABLE, NO DEFAULT. No row is rewritten, nothing is dropped.
-- Rollback strategy: inline   -- reverse DDL is at the end of this file (revert the client first)
-- Linked diagnose-doc: n/a

-- ---------------------------------------------------------------------
-- Plan docs/plans/athlete-state-as4a3-burn-correction-input.md, D1 and D4.
--
-- NULL and 0 mean the same to every reader: the formula alone. A 0 is stored
-- after "back to the formula", because the restore merge ignores a cloud NULL
-- and an older number would come back.
--
-- Writer: the client profile push (sync_profile.dart, burnCorrectionPushEntries),
-- for a user whose profile holds a correction; nothing sets one before AS4a-4.
-- Readers: both merges of the row on the client. No server code uses either
-- column, and the coach is not told of them. The restore (restore_bundle(),
-- restore-user-snapshot) hands the whole row to its owner, so it needs no new
-- version; future-prediction reads the row and takes other fields.
--
-- Both CHECKs are the client's own bounds (kBurnCorrectionMaxPct,
-- kBurnCorrectionBasisMaxLength). Of the text the client reads three parts,
-- "<job answer>|<activity level>|<katch or mifflin>", and takes anything else as
-- none.
-- RLS on user_profile is by row and the grants are on the table, so no policy
-- and no grant changes.
--
-- DEPLOY ORDERING: apply BEFORE the client merges. PostgREST refuses the WHOLE
-- profile upsert for a column it does not know.
-- ---------------------------------------------------------------------

-- Never queue behind a long lock on a hot table (the same guard as 179, 180).
SET lock_timeout = '5s';

ALTER TABLE public.user_profile
  ADD COLUMN IF NOT EXISTS burn_correction_pct integer
    CONSTRAINT user_profile_burn_correction_pct_check
    CHECK (burn_correction_pct BETWEEN -20 AND 20),
  ADD COLUMN IF NOT EXISTS burn_correction_basis text
    CONSTRAINT user_profile_burn_correction_basis_check
    CHECK (char_length(burn_correction_basis) <= 60);

RESET lock_timeout;

COMMENT ON COLUMN public.user_profile.burn_correction_pct IS
  'AS4a-3: percent by which this user''s daily burn lies from the calorie formula, as they accepted it (-20 to 20; NULL or 0 = the formula alone). Set only by the user''s own tap in the app.';
COMMENT ON COLUMN public.user_profile.burn_correction_basis IS
  'AS4a-3: what the formula was given when burn_correction_pct was learned: job answer | activity level | katch or mifflin. Without a number it says nothing.';

-- Rollback (revert the client first):
--   ALTER TABLE public.user_profile
--     DROP COLUMN IF EXISTS burn_correction_pct,
--     DROP COLUMN IF EXISTS burn_correction_basis;  (constraints and comments go with them)
