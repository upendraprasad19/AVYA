---
reviewed_at: 2026-12-23T08:05:00+05:30
staged_against: 55ae6da24
blast_radius: platform
reviewer: claude-sonnet-via-skill (two context-blind seats)
lens_set: [writer_reader_drift, unawaited_no_error_sink, guard_without_its_mirror, orphaned_body, asserted_fixture_value, blast_radius_mismatch, secrets_in_tree]
findings_count: 11
verdict: accepted
verdict_note: triaged by the author; no P0 or P1; the fixes are in the commit that adds this file; the founder decides the merge
---

# Code review: honest reload result (PR 604, 55ae6da24, CI green)

Seat A: logic and concurrency, with experiments. Seat B: tests, words, records, read-only.

## Finding 1 (P2, A): Retry by hand ignores an open workout
- **file:line:** lib/core/services/restore_health.dart `_retry`
- **status:** fixed. Both ways wait; a tap is told "Finish your workout first, then tap Retry."

## Finding 2 (P2, A and B): the workout check can say no during a workout, and can throw outside the try
- **file:line:** lib/app.dart `busy`
- **status:** fixed. The open session alone decides (the stored one starts only with the first set); a check that throws counts as busy.

## Finding 3 (P3, A, proven): the run of B is dropped when the boxes of A are still open at its start
- **status:** fixed. `ownerChanged` keeps the live user's run. New test, red without the fix.

## Finding 4 (P2, B): four rules without a test
- `restoring_screen.dart` `reachedEnd`, `shouldHealAfterRestore(partial)`, the same owner twice, the wiring of `busy`.
- **status:** fixed, each mutant red.

## Finding 5 (P3, B): seven more surviving mutants in `restore_health.dart`
- **status:** fixed (roll once, longest roll, clock back by hand, a tap and the gap, a new account's first gap, event labels).

## Finding 6 (P3, B): the answer to a tap never goes away; a tap beside a running restore says nothing
- **status:** fixed. 30 s; "A refresh is already running."

## Finding 7 (P3, B): a stored time after today is shown; no year
- **status:** the first fixed (no time named); the year not taken.

## Finding 8 (P3, B): the clearInFlight pin was loosened to the whole method
- **status:** fixed. It must stand before the health-sync step.

## Finding 9 (P3, B): records
- Wrong line for `_safeRestoreOp`, `fields_read` of app.dart, `restore_retry` as a failure, a plan test that does not exist.
- **status:** fixed.

## Finding 10 (P3, A): three repairs wait for a true success
- **status:** by design (plan 2.2), disclosed.

## Finding 11 (P3, A): a run that hangs over 15 minutes can overlap a later one
- **status:** accepted. A hung run must not block every later reload; how steps merge is unchanged.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-23** - blast-radius platform - 11 findings; 0 false_alarm; tuning: none.
