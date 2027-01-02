-- Intent: a fourth kind `recap` in workout_reminder_sends, the free Sunday recap that was really sent (first month 5): the claim then gives no workout reminder later that evening
-- Destructive?: no   -- a check is widened; no row, grant or function changes
-- Rollback strategy: inline   -- at the end of the file (set DISABLE_FREE_RECAP=true first)
-- Linked diagnose-doc: n/a   -- first month piece 5, docs/plans/2026-12-29-first-month-5-sunday-recap.md

-- workout_reminder_claim (229) answers `taken` to any row of the day but a `morning` one, so it needs no change.
-- `weekly-recap-ready` writes the row itself after the push was accepted. Safe to run twice.

DO $swap$
BEGIN
  SET LOCAL lock_timeout = '5s';
  ALTER TABLE public.workout_reminder_sends DROP CONSTRAINT IF EXISTS workout_reminder_sends_kind_check;
  ALTER TABLE public.workout_reminder_sends
    ADD CONSTRAINT workout_reminder_sends_kind_check CHECK (kind IN ('early', 'morning', 'evening', 'recap'));
END
$swap$;

COMMENT ON TABLE public.workout_reminder_sends IS
  'One row per user, the last IST day a workout reminder was claimed or the Sunday recap was sent. At most one reminder a day, none after the recap; the evening one may follow a morning one.';

-- Rollback (inline):
-- UPDATE public.workout_reminder_sends SET kind = 'evening' WHERE kind = 'recap';
-- ALTER TABLE public.workout_reminder_sends DROP CONSTRAINT workout_reminder_sends_kind_check;
-- ALTER TABLE public.workout_reminder_sends
--   ADD CONSTRAINT workout_reminder_sends_kind_check CHECK (kind IN ('early', 'morning', 'evening'));
