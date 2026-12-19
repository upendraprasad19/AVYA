---
reviewed_at: 2026-12-10T22:30:00+05:30
staged_against: 2d5e7bc89
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, unawaited_no_error_sink, guard_without_its_mirror, asserted_fixture_value]
findings_count: 8
verdict: accepted
verdict_note: two fresh read-only seats on the CI-green head 2d5e7bc89 (A writer, queue and sheet; B sync and registry). No P0. Every finding fixed on the branch in d64267ab9 and c360b074a; six mutations run by the coordinator, all red, none a compile error.
---

# Code Review: custom-exercise-delete (PR 497)

Diff reviewed: `git diff origin/main...2d5e7bc89`. Plan `docs/plans/custom-exercise-delete.md`.
Decisions the seats were told not to re-open: no cascade, the stated limits, the server-owned flag,
the fingerprint keeping the old content, the two opt-out switches.

## Finding 1 (seat A) — P1 — guard_without_its_mirror
- **file:line:** lib/features/train/widgets/create_custom_exercise_sheet.dart (`_snack`, the delete refusals and the SAVE not_found)
- **claim:** every refusal went to a snackbar. The sheet is a modal bottom sheet with no Scaffold, so the snackbar belongs to the page behind it and is covered: a refused delete of an approved exercise, a vanished row and a failed delete showed nothing. `find.text` in the test finds a covered snackbar, so the test was green.
- **verification:** read the sheet's `_showError`; `test/widgets/custom_exercise_delete_sheet_test.dart` cases 8, 8b, 8c, 9 (`inSheetError`, `find.byType(SnackBar)` nothing).
- **status:** accepted, fixed in d64267ab9 (one inline line, key `custom_exercise_error`; the two older update-failure snackbars moved inline too, copy constant `customExerciseUpdateFailed`). Mutation M1 (inline line back to a snackbar): 1 test red.

## Finding 2 (seat A) — P2 — guard_without_its_mirror
- **file:line:** create_custom_exercise_sheet.dart `_deleteOnce`
- **claim:** an edit snapshot with no `_key` made DELETE EXERCISE a silent no-op; SAVE had the same guard with feedback.
- **verification:** test case 8d.
- **status:** accepted, fixed in d64267ab9.

## Finding 3 (seat A) — P2 — writer_reader_drift (comment)
- **file:line:** lib/core/services/custom_exercise_rules.dart `shownCustomExerciseId`
- **claim:** the comment said the repository shows by this rule; `ExerciseRepository.getCustomExercises` substitutes the key only for a NULL id. No writer makes an empty or non-String id, so no behaviour differs.
- **verification:** read `exercise_repository.dart` near the `ex['id'] == null` line.
- **status:** accepted, comment corrected in d64267ab9.

## Finding 4 (seat A) — P2 — asserted_fixture_value
- **file:line:** test/widgets/custom_exercise_delete_sheet_test.dart
- **claim:** the delete's not_found and generic branches were never run; the locked sentence exists as two constants with nothing tying them.
- **verification:** cases 8b, 8c and the equality assertion at the top of the second test.
- **status:** accepted, fixed in d64267ab9. Mutation M2 (not_found worded as the generic line): 1 test red. The switch-reads test's file-set granularity is left as it is: it matches the food twin's pin and the per-site behaviour is covered by the engaged-switch cases.

## Finding 5 (seat B) — P2 — writer_reader_drift (registry line cites)
- **file:line:** docs/sot_registry.yaml, every `line_range:` citing a file this branch changed
- **claim:** the branch shifted only the cites the parity gate flagged (the gate checks that the first symbol appears in the slice and skips prose methods), so 64 cites of `sync_community.dart`, `sync_service.dart`, `workout_write_service.dart` and others no longer pointed at their method.
- **verification:** map each cite of origin/main's registry through `git diff -U0 origin/main -- <file>`; `dart run scripts/check_sot_registry_parity.dart`.
- **status:** accepted, fixed in d64267ab9: all 64 re-derived from main's registry by the diff's hunks, the five new entries re-cited by hand to the real method ends.

## Finding 6 (seat B) — P2 — test teeth
- **file:line:** lib/core/services/sync/sync_community.dart, the bounded adoption call in `_restoreCustomExercises`
- **claim:** no test held the writer lock during a restore; removing the `.timeout` changed no result.
- **verification:** test/sync/custom_exercise_approved_flag_test.dart "a writer stuck in its lock does not stall the restore".
- **status:** accepted, fixed in d64267ab9. Mutation M6 (bound removed): 1 test red.

## Finding 7 (seat B) — P2 — test teeth
- **file:line:** lib/core/services/workout_write_service.dart `adoptCloudApprovedExercises`, the two owner checks
- **claim:** the one owner test tripped both checks, so neither was pinned alone, nor the late case (owner changes while the adoption waits for the lock).
- **verification:** three cases in the approved-flag test (sync view only, Hive owner only, owner change behind a held lock).
- **status:** accepted, fixed in d64267ab9 and c360b074a. Mutations M3 (sync-view check removed): 2 red; M5 (Hive-owner check removed): 1 red; M4 (both removed): 3 red.

## Finding 8 (seat B) — P2 — pin edit
- **file:line:** test/ai_coach/coach_client_key_request_test.dart
- **claim:** the window went 1200 to 1300 for one added statement of 45 characters; 1250 keeps the old slack.
- **verification:** offset of `CoachInteractionRepository.clearInFlight();` from `void _onUserChanged() {` is 1211.
- **status:** accepted, fixed in d64267ab9 (1250).

## Checked and clean (both seats)
Drain, settle and adoption match the food twin step for step (owner checks at each sink, `drained` before the entry leaves, removal by id and time, one failure report per pass). The DELETE's third filter is valid PostgREST and the stub applies it. `forFingerprint: true` is byte-identical to main's projection. All four switch combinations of the two custom deletes are covered. Both callers of `upsertCustomExercise` are correct under the new rules. The shared `_saving` flag and the `mounted` re-checks hold across the dialog.

## Founder triage notes
None needed: no finding was a product decision.

## Tuning entry
- **2026-12-10** - blast-radius platform - 8 findings; 0 false_alarm; tuning: none to the lens set. The snackbar-behind-a-sheet sub-check (2026-12-06) caught finding 1 as written. Finding 5 repeats the inserted-lines sub-check: shifting only what the parity gate flags is not the method; map EVERY cite from main's registry through the diff (script kept the method: align main's registry to the branch's, then map).
