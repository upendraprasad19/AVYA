---
reviewed_at: 2026-12-21T16:24:22+05:30
staged_against: fbefbb935
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, dead_code, contract_test_coverage, ist_throughout, sot_registry_completeness]
findings_count: 11
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), after every finding was answered and CI was green on c464ae123
---

# Code Review (seat B) - fbefbb935

## Finding 1 - P1 - guard_without_its_mirror
- **file:line:** lib/core/services/workout_write_service.dart (mergeRestoredSessionChanges, `final key = sessionChangesKey(istDate);`)
- **claim:** "the restored day is the row's string, never a DateTime" (plan D3, A-2) has no failing test: a DateTime round trip is the identity at IST, the only zone the suite runs in. The mutant survives at IST and reddens 14 tests at Pacific/Kiritimati.
- **verification:** key = `sessionChangesKey(istDateStr(DateTime.parse(istDate)))`; run test/sync/session_changes_sync_test.dart with TZ=Asia/Kolkata (green) and TZ=Pacific/Kiritimati (14 red).
- **suggested-fix:** source pin in session_changes_walks_and_scans_test.dart over mergeRestoredSessionChanges and _restoreSessionChanges (no DateTime, istDateStr(, .parse(, tryParse() with a matcher control.
- **status:** fixed: source pin `the restored day stays a string` over both methods; the author's DateTime mutant is red there

## Finding 2 - P1 - contract_test_coverage
- **file:line:** lib/core/services/sync_flags.dart:709
- **claim:** "a throwing read keeps the copy ON" (plan D4) is unpinned; catch returning false survives.
- **verification:** mutate the catch; run session_changes_sync_test.dart.
- **suggested-fix:** one test with the config box closed asserting true (sibling: restore_legacy_paging_behavioral_test.dart:752).
- **status:** fixed: `the kill switch: a read that throws keeps the copy ON` (no Hive open); mutant red

## Finding 3 - P2 - guard_without_its_mirror
- **file:line:** lib/core/services/sync/sync_workout.dart (_sessionChangesOwnerGone)
- **claim:** the Hive-owner operand is unpinned; account-change tests flip only the live-user resolver.
- **verification:** drop the second operand; suite green.
- **suggested-fix:** change the Hive session owner during the read; assert no marker and no fingerprints.
- **status:** fixed: `another Hive session open` and `the Hive session changes during an EMPTY read`; dropping the operand is red

## Finding 4 - P2 - contract_test_coverage
- **file:line:** lib/features/train/services/session_changes.dart (_dayShape)
- **claim:** the `^` anchor is unpinned; without it 'x2026-12-20' passes the shape and int.parse throws out of sessionChangesRow and restoredSessionOf.
- **verification:** remove `^`; session_changes_test.dart green.
- **suggested-fix:** add prefixed dates to both refusal lists.
- **status:** fixed: text before and after a date in both refusal lists; both anchor mutants red

## Finding 5 - P2 - sot_registry_completeness
- **file:line:** docs/naming_conventions.md:92
- **claim:** the row says "Sole writer recordSessionChanges" and later "second writer mergeRestoredSessionChanges".
- **verification:** read the row.
- **suggested-fix:** name both writers.
- **status:** fixed: the row names both writers

## Finding 6 - P3 - dead_code
- **file:line:** lib/features/train/services/session_changes.dart (withRestoredSessions)
- **claim:** the final readable.sort is unobservable; the incoming readable filter, an unreadable stored entry holding an incoming id, the top-level String-key guard and the key collision after replacement are unpinned.
- **verification:** mutants B2, B4, B9, B12, B13 survive.
- **suggested-fix:** drop the sort or pin raw order; one case each.
- **status:** fixed: the raw stored order, the unreadable incoming one, the unreadable stored entry with an incoming id and the non-String top-level key are pinned; the sort stays (it orders the stored list). The key collision after U+FFFD replacement stays as it is: last wins, unreachable from the app's own fixed keys

## Finding 7 - P3 - contract_test_coverage
- **file:line:** lib/core/services/sync/sync_workout.dart (restoreSessionChangesIfOwed, _restoreSessionChanges, _syncSessionChanges)
- **claim:** marker >= vs ==, ensureFreshToken before the read and the first owner pre-check survive; the inner index.aborted break is redundant.
- **verification:** mutants B6, B11, B22, B8.
- **suggested-fix:** pin a marker above this build's version; drop or keep the break knowingly.
- **status:** fixed: a marker of a later build, the token refresh and the entry check are pinned (mutants red); the inner break is removed

## Finding 8 - P3 - guard_without_its_mirror
- **file:line:** test/contracts/session_changes_walks_and_scans_test.dart
- **claim:** the split scan lets the literal session_changes appear anywhere in four large files and the store functions anywhere in sync_workout.dart.
- **verification:** read the diff.
- **suggested-fix:** per-file occurrence counts.
- **status:** fixed: the store's mentions are counted per file

## Finding 9 - P3 - sot_registry_completeness
- **file:line:** docs/audit/open_issues.md OI-718; docs/plans/athlete-state-as1c-session-changes.md:98,113
- **claim:** OI-718 is OPEN with "no push, no restore"; the old plan still says device only; the plan omits the weeklyFullSync _liveUserId change; the marker has no registry hive entry.
- **verification:** grep.
- **suggested-fix:** close OI-718 at landing; add pointers.
- **status:** fixed: OI-718 closed and archived; pointer in the old plan; the plan names the `_liveUserId` change; the marker is described in the registry concept `session_changes_store` and in the naming glossary

## Finding 10 - P3 - contract_test_coverage
- **file:line:** test/sync/session_changes_sync_test.dart (T6 "a record that holds the lock first")
- **claim:** passes without a lock (no contention); _sessionChangesNotPushed is process-static so the once-per-run test is order-dependent.
- **verification:** read.
- **suggested-fix:** rename; note the dependency.
- **status:** fixed: renamed. The lock itself is pinned by order in the next test. The once-per-run test uses its own session id, so the process-wide set does not tie it to another test

## Finding 11 - P3 - ist_throughout
- **file:line:** lib/features/train/services/session_changes.dart (_isRealDay)
- **claim:** '0000-01-01' passes but Postgres date has no year 0.
- **verification:** DateTime.utc(0,1,1) is valid in Dart.
- **suggested-fix:** require year >= 1.
- **status:** fixed: year 1 on; mutant red

## Seat A (sync, races, accounts; same commit)

A second seat on the same commit gave `accept`: no P0, no P1. Its findings and the answers (numbers as in its report):

| Finding | Answer |
|---|---|
| CR-A1 (P2) the token refresh before the read has no test | fixed with Finding 7 |
| CR-A2 (P2) the Hive half of the owner check has no test | fixed with Finding 3 |
| CR-A3 (P3) a merge that adds nothing must not write | fixed: a Hive watch sees no put; mutant red |
| CR-A4 (P3) a switch away and back inside one read sets the marker on a partial read | fixed: the session generation is part of the owner check; test and mutant |
| CR-A5 (P3) a push pass that overlaps the restore causes one more identical push | no change: stated in the plan; the server's no-op trigger drops it |
| CR-A6 (P3) after a refused write during an account switch the push reads a closed box | fixed: the account is checked before each read; the test fails without it |
| CR-A7 (P3) year 0 | fixed with Finding 11 |
| CR-A8 (P3) a merge that locks another key is seen as a hang, not a red assertion | no change: the hang is a failing run; the lock is pinned by order |
| CR-A9 (P3) a stale count in a comment of `simulation_service.dart` | fixed: the number is removed |
| CR-A10 (P3) a push fired before the put | no change needed: `session_changes_writer_behavioral_test.dart` pins the order; the seat's mutant is red there |
| CR-A11 (P3) two guards with no visible effect | the entry check now has a test; the outer one is part of the CR-A6 fix |
| CR-A12 (P3) the sync domain's wiring has no test | fixed: `the workouts sync domain restores and pushes it`; both mutants red |

The author ran 21 mutants on the fixes, among them the seat's unrun A17, A19, A20, A22, A23 and A24: all red (one survived first, the check of CR-A6, and got its test). A16 is the removed inner break.

## Delta review of the fixes (a third seat, `c464ae123` against `fbefbb935`)

`accept`: no P0 to P2. It read every "fixed" answer above against the code and found none false, and ran 10 mutants of its own (8 red, 2 survived, both explained here). It did not re-run the author's 21 mutants. Its four P3 notes:

| Note | Answer |
|---|---|
| The owner check right after the read has no test that fails without it | no change: it only saves work. The merge refuses another owner under its lock, and the last check withholds the marker |
| The owner check of the restored fingerprints is caught by the marker test only | no change: the mutant is red |
| After an abort the rest of that day can still log `session_changes_not_pushed` | no change: an event about a session that cannot be sent, true for that session; nothing is written |
| The plan-review record says `bpass: pending` | set with this verdict |

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): every finding is fixed or answered with its reason, and CI was green on `c464ae123` (the plan-generator sweeps included).

## Tuning entry
- **2026-12-21** - blast-radius platform - 11 findings; 0 false_alarm; tuning: a guarantee about a zone ahead of IST is proven only by a run or scan for it; mutate the date path and run it at Pacific/Kiritimati.
