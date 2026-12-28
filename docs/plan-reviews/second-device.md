---
branch: second-device
date: 2026-12-29
plan: docs/plans/second-device.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/169804e66-review.md
---

# Plan-review record: a second device adds to the workout

**Ground truth.** The loss is read from the code and reproduced against the stub server (switch off: `set_number` 1 is sent where the cloud holds two sets); the live data cannot show it, a loss looks like an edit there. `sync_workout.dart` `_syncExerciseLogs`, `workout_write_service.dart` `logExercise`, migration 155 at 7534b7c3e.

**Execution mode:** inline, one worktree.

## Round 1 (329d7217a, all checks of GitHub green, sweeps included): needs-changes, 1 P1, 1 P2, 4 P3; the code review of the same head: 1 P2, 7 P3

| Finding | Answer |
|---|---|
| P1, and P2 of the code review: a log that waits counts as sent, a sign-out wipes it | The pass counts a gap (`_passGaps`); tested on `flushForSignOut`. |
| P2: an edit sheet opened before the join drops the joined sets | `editLog(setsWhenRead:)` refuses, the sheet says why; tested on the real sheet, with a second save. |
| P3: the plan misses windows (two devices in one moment, a delete not sent yet, a clock ahead, a failed read that is no outage) | In section 2 and 4; a time more than a day ahead is not waited for. |
| P3: the time of the joined sets can swallow an equal set logged within the minute | Two minutes before the cloud's write. |
| P3: an own exercise of another type on the other device | Said in section 4. |
| P3 of both: the switch does not bring the old behaviour back; the account is not checked at the entry and before the put | No mark is set with the switch on; checked at the entry, after the reads and after the writes, nothing awaited between check and puts. |
| P3: summaries read before the sets | The sets first; tested. |
| P3: the restore's signal resets the picked week and more | Only the workout screens read again (`invalidateWorkoutSurfaces`). |
| P3: five breaks stay green | Tested, or the guard is gone (the lock, the check for a restore). |
| P3: a push meets a log that is being moved on both days | Put and delete start without a pause; tested. |
| P3: false sentences, a made-up set of 0 x 0 | Corrected; such a summary gives no set. |

## Round 2 (169804e66, all checks of GitHub green, sweeps included): converged, 6 P3; the code review of the same head: 1 P2, 7 P3

| Finding | Answer |
|---|---|
| P2 of the code review, P3 here: a move whose put fails loses the log | The put is awaited before the delete, as on main; a log that is being moved takes no sets. Tested, both. |
| P3: after a save, a cardio row whose count was above its list is refused with a sentence that is not true | The sheet takes the stored count; tested. |
| P3 of both: a log with totals only loses them at the join | Said in section 4 (OI-393's open part). |
| P3: the wait of up to a day, the two reads within the coach's and the sign-out's limit, "not on one that exists" | Said in the plan. |
| P3: one counter of gaps for workouts and meals | As it was: the meals' mark goes with the next pass. |
| P3: a summary without a time; the last of two queued deletes instead of the newest | The first does no harm (the time only keeps two sets apart); the second fixed and tested. |
| P3 of the code review: one failing put stops the count and the screens; `editLog` works on a row read before its lock; the restore's check is gone unsaid; the account's filter untested | Fixed and tested; said in the plan. |

## Last look at the answers (99f98fd2a, all checks of GitHub green, sweeps included): 2 P3

Two moves at once shared the set of logs being moved, and the first to end emptied it: each takes out its own now. The edit sheet read its new number of sets from the box, where others may just have come in: `editLog` returns the number it stored. Both tested.
