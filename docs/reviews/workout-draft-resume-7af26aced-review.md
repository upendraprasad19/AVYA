---
reviewed_at: 2026-12-27T21:00:00+05:30
staged_against: 7af26aceda8467d2eeef8a7cf2d6a21d332d8b41
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 11
verdict: accepted
---

# Code review: the unfinished workout (PR 707)

Two fresh context-blind seats on the committed diff `origin/main...7af26aced`, CI green on that commit: seat A the session and the
save, seat B the streak, the freeze and midnight. No P0 or P1. Both found the missing repaint (finding 4).

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** lib/features/train/providers/train_provider.dart (`_persistCompletionWrites`), lib/core/services/workout_write_service.dart (`logExercise`)
- **claim:** set times counted from START met the 60 s duplicate window: equal sets the coach logged around START were dropped at COMPLETE. The code before this branch kept them.
- **verification:** `grep -n "exactTimes" lib/core/services/workout_write_service.dart`
- **status:** accepted, fixed: `exactTimes` matches the exact time only.

## Finding 2 - P2 - writer_reader_drift
- **file:line:** lib/core/utils/calendar_day_status.dart, lib/core/services/workout_schedule_read_service.dart (`lapseFacts`), lib/features/train/screens/train/week_rows.dart
- **claim:** Home's strip, Train's week list and the coach's count called the held day missed while Home offered RESUME for it.
- **verification:** `grep -rn "heldDay" lib`
- **status:** accepted, fixed in all three.

## Finding 3 - P2 - asserted_fixture_value
- **file:line:** test/features/home/unfinished_workout_slot_test.dart
- **claim:** the real observer's release, its three calls and Home's own check could be deleted with every test green.
- **verification:** `grep -n "real observer" test/features/home/unfinished_workout_slot_test.dart`
- **status:** accepted, fixed: the real observer over a held Friday, Home alone, an app left open over midnight.

## Finding 4 - P3 - writer_reader_drift
- **file:line:** lib/features/home/widgets/unfinished_workout_slot.dart
- **claim:** a missed line written after Home's first frame was never drawn.
- **verification:** `grep -n "initState" -A10 lib/features/home/widgets/unfinished_workout_slot.dart`
- **status:** accepted, fixed: the slot runs the check itself and repaints.

## Finding 5 - P3 - guard_without_its_mirror
- **file:line:** lib/core/services/unfinished_workout_store.dart (`missedDay`, `sweep`)
- **claim:** "it wasn't saved" could be false: the day was logged through the coach since, or the app was closed inside COMPLETE.
- **verification:** `grep -n "_partlySaved\|missedDay" lib/core/services/unfinished_workout_store.dart`
- **status:** accepted, fixed.

## Finding 6 - P3 - guard_without_its_mirror
- **file:line:** lib/core/services/unfinished_workout_store.dart (`remove`)
- **claim:** DISCARD with the kill switch on left the draft; it came back when the switch went off.
- **verification:** `grep -n "alsoOff" lib/core/services/unfinished_workout_store.dart`
- **status:** accepted, fixed.

## Finding 7 - P3 - guard_without_its_mirror
- **file:line:** lib/features/train/services/log_exercise_logic.dart (`LogExerciseController.log`)
- **claim:** a LOG after the end read an empty exercise list and threw.
- **verification:** `grep -n "ran out" -A4 lib/features/train/services/log_exercise_logic.dart`
- **status:** accepted, fixed.

## Finding 8 - P3 - guard_without_its_mirror
- **file:line:** lib/core/services/swap_service.dart (`_lockFor`)
- **claim:** the missed-day rescue could move the held day away.
- **verification:** `grep -n "heldDay" lib/core/services/swap_service.dart`
- **status:** accepted, fixed: refused as started.

## Finding 9 - P3 - writer_reader_drift
- **file:line:** docs/sot_registry.yaml
- **claim:** one registry range (`currentPlanProvider`, 886-921) points inside another function; it did before this branch.
- **verification:** `grep -n "final currentPlanProvider" lib/features/train/providers/train_provider.dart`
- **status:** accepted, fixed: the range names `workoutDayDataFromScheduleRow`, which holds the check.

## Finding 10 - P2 - writer_reader_drift (third seat, on the fixes: commit 19c370ef5)
- **file:line:** lib/features/train/repositories/workout_repository.dart (`_eligibleDaysBack`)
- **claim:** the coach's adherence and day-of-week counts still called the held day missed.
- **verification:** `grep -n "held" lib/features/train/repositories/workout_repository.dart`
- **status:** accepted, fixed. `completionRateOverWindow` counts the day on purpose: without it the rate rises for three hours, and a rank once given stays.

## Finding 11 - P3 - guard_without_its_mirror (third seat)
- **file:line:** lib/core/services/workout_write_service.dart (`logExercise`, `exactTimes`)
- **claim:** a set corrected after the app was closed inside COMPLETE was stored beside its old values (recorded before as a residual).
- **verification:** `grep -n "again.contains" lib/core/services/workout_write_service.dart`
- **status:** accepted, fixed: the time names the set, the later values replace the stored ones.

Noted, not fixed: a partly saved row whose last writer is the coach or the edit sheet can still get the "wasn't saved" line (unproven, narrow).

## Tuning entry
- **2026-12-27** - blast-radius platform - 11 findings; 0 false_alarm; tuning: when a fix says "nowhere X", give the next seat the claim itself to break; it found the reader the first sweep missed.
