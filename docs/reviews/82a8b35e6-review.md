---
reviewed_at: 2026-12-18T17:10:00+05:30
staged_against: 82a8b35e6
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch]
findings_count: 4
verdict: pending
verdict_note: advisory at account tier; the plan-review record cites this file, accepted only after every finding below is terminal and CI is green
---

# Code Review — 82a8b35e6 (usage counters: daily reset for the signed-in user)

Fresh seat, no conversation context. Result: no P0, no P1. Every question came back clean except the four items below.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/auth/screens/restoring_screen.dart:586 (`_onContinueAnyway`)
- **claim:** CONTINUE opens the session and goes to /home without `runRolloverNow`. With the boot call now a no-op, a user who taps CONTINUE keeps yesterday's counters until the next dated resume or the midnight timer. Pre-existing (the boot reset never touched the user box), not a regression.
- **verification:** read `_goHome` (326, 537) vs `_onContinueAnyway`; both other paths await the rollover before `context.go`.
- **suggested-fix:** run the reset inside the continue path.
- **status:** fixed in the follow-up commit. `restoring_screen.dart` is at its 800-line cap (Gate god-screen-max-lines), so the reset runs from `healAfterRestoreWhenSucceeded` (part file `restoring/heal_after_restore.dart`, attached only by the CONTINUE path) through `DayRolloverObserver.resetUsageCountersInSession`. Test R9 (behavioral, restore never settles) and R10 (source pin, presence only); mutants (reset call removed: 1 red; heal attach removed: 1 red).

## Finding 2 — nit — writer_reader_drift
- **file:line:** lib/core/services/user_config_migrator.dart:81-82, 178-190
- **claim:** the once-per-device migrator still copies a configBox `last_daily_reset` into `userBox` when `userBox` lacks it. A device that had not yet run it and was last stamped today by the old boot call copies "today" next to old counters and skips one day's reset.
- **verification:** read the migrator; pre-launch, testing accounts only, self-heals the next day.
- **status:** verified_clean, no change; recorded in the diagnose doc.

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** lib/core/services/usage_counter_service.dart:255 (`checkAndResetCounters`)
- **claim:** the owner is checked once, before `_withLock`. If the owner changes while the call waits, the writes land in the shared configBox (no owner) or zero the next account's counters. Same check-once idiom as OI-540.
- **verification:** confirmed by reading; the lock body re-read the stamp but never the owner.
- **suggested-fix:** capture the owner at entry and re-check it inside the lock.
- **status:** fixed in the follow-up commit. Tests R7 and R8 through the seam `debugAfterResetLockForTests`; mutant (re-check removed): 2 red.

## Finding 4 — nit — blast_radius_mismatch
- **file:line:** lib/core/services/migrated_key.dart:92-110
- **claim:** a throwing `userBox.put` makes `MigratedKey.write` fall back to configBox, and the own-box stamp read then resets on each rollover (cold start, dated resume, midnight). No test covers it.
- **verification:** not worse than before the fix (the user box is broken for every key in that state); the server caps (migrations 129, 153, 204, `consume_quota`) are the authority and `usage_counters` is service-role only.
- **status:** verified_clean, stated in the diagnose doc as not covered by a test.

## Founder triage notes
(pending: accept once CI is green)

## Tuning entry
- **2026-12-18** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (the seat found two real guard-mirror gaps by reading the call sites and the lock; the lens already covers them).
