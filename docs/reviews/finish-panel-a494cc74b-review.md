---
reviewed_at: 2026-12-27T16:00:00+05:30
staged_against: a494cc74bfd7dbc3c4ca6e0ae40d4e1bbaca4bb5
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 4
verdict: accepted
---

# Code review: finish panel (PR 703)

One fresh context-blind seat on the committed diff `origin/main...a494cc74b`, CI green on that commit. No P0, P1 or P2.

## Finding 1 - P3 - writer_reader_drift
- **file:line:** lib/features/train/screens/active_workout/finish_dock.dart (`_start`)
- **claim:** an exercise removed (or swapped for a chat-logged one) while the panel is open leaves the boxes on the removed exercise's time.
- **verification:** `grep -n "_start" lib/features/train/screens/active_workout/finish_dock.dart`
- **status:** accepted, fixed: the panel is keyed by the list of exercise names. Test "an exercise removed while the panel is open", red without the key.

## Finding 2 - P3 - writer_reader_drift
- **file:line:** lib/features/train/services/log_exercise_logic.dart (`finishSeconds`)
- **claim:** an extra set logged, undone and removed still sets the duration, because the time was kept per exercise.
- **verification:** `grep -n "logSeconds" lib/features/train/providers/train_provider.dart`
- **status:** accepted, fixed: the time is kept per set (`logSecondsKey`). Test "an extra set logged, undone and taken away".

## Finding 3 - P3 - guard_without_its_mirror
- **file:line:** lib/features/train/screens/active_workout/screen.dart (`_trackFinishSave`)
- **claim:** `setState` without a `mounted` check when the dialog outlives the screen; no route to it was found.
- **verification:** `grep -n -A6 "void _trackFinishSave" lib/features/train/screens/active_workout/screen.dart`
- **status:** accepted, fixed (defensive, no test: no route reaches it).

## Finding 4 - P3 - missing_input
- **file:line:** lib/features/train/screens/active_workout/finish_dialog.dart
- **claim:** the dialog's LOG-mode start value always equals the timer, so the branch is untestable.
- **verification:** `git show a494cc74b:lib/features/train/screens/active_workout/finish_dialog.dart | grep -n finishSeconds`
- **status:** accepted, fixed: the branch is gone, the dialog starts from the timer as before.

## Tuning entry
- **2026-12-27** - blast-radius account - 4 findings; 0 false_alarm; tuning: none.
