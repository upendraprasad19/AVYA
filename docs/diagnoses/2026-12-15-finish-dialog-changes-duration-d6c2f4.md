---
bug_id: d6c2f4
date: 2026-12-15
batch: number-field 3c-2b (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [e5b1c8, 6a1c4f, 3e7b1d, e3a6c1]
recurrence: "Same class as 3e7b1d (3a-1: the onboarding goal weight silently clamped), e5b1c8 (3c-2a) and 6a1c4f (3b): an input path that silently changes the number the user typed (here a clamp and a fallback at save). The known-good fix is the same: refuse and say so, never change the number. A grep of docs/diagnoses for 'finish dialog', 'setElapsedSeconds' and 'clamp(0, 59)' on 2026-12-15 also finds e3a6c1 (OI-361, the zero-set COMPLETE block in this dialog); that is a different defect, and its blocked rule is kept unchanged here."
symptom: |
  Active workout, FINISH: the dialog's MIN and SEC boxes were plain TextFields with no input rule, and COMPLETE saved `(int.tryParse(min) ?? elapsedMins).clamp(0, 999) * 60 + (int.tryParse(sec) ?? elapsedSecs).clamp(0, 59)`. A pasted `90` seconds saved as 59, `-5` as 0, an empty box as the timer's value, and a timer above 999 minutes as 999, all without a sign. Found by the number-field inventory (2026-12-14).
concept: active_workout_set_logging
sot_registry_entry: active_workout_set_logging
writers:
  - { file: lib/features/train/screens/active_workout/finish_dialog.dart, method_or_widget: "_FinishDurationDialogState COMPLETE handler (setElapsedSeconds; was the clamp in _showFinishDialog)", line: 240 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "completeWorkout (markCompleted durationSec: state.elapsedSeconds)", line: 2648 }
hive_key_prefix: not_applicable
hive_key_formula: "wlog_<date> duration via WorkoutWriteService.markCompleted; the write itself is unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/features/train/log_exercise/log_exercise_finish_dialog_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "clamp(0, 59) / clamp(0, 999) on the finish duration", absent: true, scope: "lib/features/train/screens/active_workout/finish_dialog.dart" }
proposed_fix: |
  The dialog body is a private StatefulWidget (`_FinishDurationDialog`) that owns the MIN and SEC controllers and disposes them in its own `State.dispose` (the old code never disposed them). Both boxes are the shared `WardNumberInput`: MIN 3.0 (Next), SEC 2.0 (Done), refused never cut. The pure `finishDurationSeconds(min, sec)` returns the seconds, or null when a box is empty or not a whole number or the seconds are above 59. While it is null COMPLETE is disabled (beside the OI-361 `blocked` rule, unchanged), the `MIN : SEC` label turns `AppColors.warn`, and a warn line `kFinishDurationInvalidMessage` ('Enter whole minutes and 0–59 seconds.', `set_log_copy.dart`) says why, so the cue is not colour alone (B-pass nit 2); the dialog is scrollable while that line shows (the R7-01 rule). COMPLETE saves exactly what the boxes hold, with no clamp. Behaviour changes, stated for the device check: an empty box now disables COMPLETE instead of saving the timer's value; a timer above 999 minutes saves as it is (its 4-digit prefill stays editable by the shared field's old-text rule). The order pin `onComplete?.call();` then `Navigator.of(ctx).pop();` then `.completeWorkout();` holds (`final ctx = context;` in the handler). Layout (plan fold P2-7): the boxes stay 56 dp so U-D5 holds; their horizontal content padding goes from 8 to 4, because three Fraunces digits at 22 px measure 40 px at w600 (advances 937..1350 of 2000 em, letter spacing -1.5, read from the font file), exactly the 40 px the old padding left. That padding is measured, not pinned by a test (a TextField scrolls rather than overflows, so a widget test cannot see the clip).
regression_test_planned: |
  test/features/train/log_exercise/log_exercise_finish_dialog_test.dart group '3c-2b: the finish duration is the one typed (d6c2f4)': finishDurationSeconds over valid, 59/60/90 s, empty, negative, decimal and 1000 min; 90 s disables COMPLETE and turns the label warn, 30 s enables it and saves exactly 750 s; an empty box disables COMPLETE and a tap completes nothing; a 60005 s timer saves 60005 (was 999:05); MIN refuses a 4th digit, SEC a 3rd, Next on MIN and Done on SEC.
mutation_proof: |
  B-pass folds (5 more, all red): maxDecimals 0 -> 1 (1 failure, the '.' pin), clearState removed from COMPLETE (2), CONTINUE a no-op (1), the reason line removed (1), the scroll rule ignoring the duration (1).
  Rule 21, mutated in place with each replacement asserted (count 1) and restored (git diff showed only the intended change after), every mutant red against the finish dialog test file, none a compile error: the clamp restored with COMPLETE always enabled (3 failures), the seconds bound 59 -> 99 (2), MIN 3 digits -> 2 (1), the label never warn (1), an empty MIN read as 0 (2), MIN given Done instead of Next (1).
impact_analysis: |
  Client only. The pins that read finish_dialog.dart (active_workout_set_logging_behavioral_test order pin, log_exercise_card_logged_in_chat_test, active_workout_resume_guard_behavioral_test) are green unchanged. Not verified here: the dialog on a phone keyboard with a 3-digit minute value (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "finish_dialog.dart _FinishDurationDialog + finishDurationSeconds; finish dialog tests 15/15 green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "completeWorkout writes durationSec: state.elapsedSeconds through markCompleted, unchanged; the test reads the state the save reads." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1)." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Train: the finish dialog changed the workout duration without saying so

Fixed in number-field 3c-2b. See the frontmatter for the writer, reader, fix, tests and mutation proof.
