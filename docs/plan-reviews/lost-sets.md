---
branch: lost-sets
date: 2026-12-28
plan: docs/plans/lost-sets.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ff4fbfa5f-review.md
---

# Plan-review record: a restored workout keeps its sets

**Ground truth.** Read-only queries of 2026-12-28 on one tester's account: 264 live summaries with one identical `completed_at` (2026-12-12 19:16:16 IST, the end of a restore) and `set_number` 1, each beside a tombstone with the true count; no other account; 71 live summaries with several sets, none without set rows. `sync_workout.dart` `_restoreExerciseLogs`, `exlog_key_migrator.dart`, migration 155 at beece294b.

**Execution mode:** inline, one worktree.

## Round 1 (e3e8f6ac8, all checks of GitHub green, sweeps included): needs-changes, 2 P1, 2 P2, 3 P3; the code review of the same head: 5 P3

The version they read stored the totals, kept the migrator from making a set out of them, and let the next restore write the sets in.

| Finding | Answer |
|---|---|
| P1: `logExercise` on such a row still sends one set | Another design: such a row is not stored any more. What stays, a set logged where the cloud's log is not on the device, was so before; OI-393 says now what it costs. |
| P1: sets that came only in part are stored with the smaller count, and the restore's own push sends it | Left out like a log without any (`lacksItsSets` compares the counts); tested. |
| P2, and P3 of the code review: the filling-in takes back a user's own edit | Gone with the filling-in: local wins, without exception. |
| P2, and P3 of the code review: a group the migrator leaves alone stays for good | The migrator is unchanged. |
| P3 of both: with the switch set the rule still runs and the event is sent | Behind the switch; tested. |
| P3: rows the rule misses: a count of 0 or null, ids that are no UUID | The rule does not look at ids any more; a row without a count says nothing about sets and is stored as before (said in the plan). |
| P3 of the code review: breaks that stay green | The event and its count are tested; the other two concern code that is gone. |
| P3 of both: `cross_account_guard`, the registry entry, "cancelFor still runs", old per-set rows, no "what a user sees", OI-393 | Corrected, or gone with the design. |

## Round 2 (2add8498f, all checks of GitHub green, sweeps included): needs-changes, 1 P1, 2 P2, 3 P3; the code review of the same head: 1 P2, 7 P3

| Finding | Answer |
|---|---|
| P1, and P2 of the code review: an account whose logs have no set rows at all fails for ever and gets no log | Measured on all accounts: 358 live summaries of 9 accounts, none lacks a set row. The failure no longer keeps the other logs away; what stays is written in the plan, section 2. |
| P2: the throw keeps whole logs away too | They are stored; the part fails after them. |
| P2 and P3: the plan says the history "stays closed" where it does not; nothing tries again before the next start | The plan says what happens, for both cases. |
| P3 of both: the checks run before "this device holds it" | One check, behind it. No event and no failure for a device that lacks nothing; tested. |
| P3 of both: breaks that stay green | The second check, the key and the filter they hit are gone with the redesign. The event, its count and its place are tested; 17 breaks red. |
| P3: a failed read is reported under two names | Meant: one is the read, one the part. An empty read has only the second. |
| P3: the event has no owner check | A count, no personal data; as every event of the restore. |
| P3: with `disable_exlog_restore_dedupe` an older row could take the place of the one left out | Two live rows of one log cannot exist since migration 155. |
| P3: no test through the fan-out and the single call | Both hand their rows to this one function; `launch_restore_tells_screens_behavioral_test.dart` and `restore_honest_result_test.dart` run the whole restore with exercise logs. |
| P3: migrator line, registry readers, event listed as a failure, the switch left set in the test, OI-393 | Corrected. |

## Last look at the third version (ff4fbfa5f, all checks of GitHub green, sweeps included): 0 P0, 0 P1, 0 P2, 4 P3

Two placements of the check had no test, and the plan promised more than it holds ("comes with the next restore"). Both corrected; the dispositions are in the review. After it only tests and documents changed.
