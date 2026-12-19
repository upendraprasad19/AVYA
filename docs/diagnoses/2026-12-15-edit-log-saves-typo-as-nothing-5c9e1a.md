---
bug_id: 5c9e1a
date: 2026-12-15
batch: number-field 3c-2c (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [e7240a, 3a9c1f, 6a1c4f, d6c2f4]
recurrence: "Recurrence of two known classes, fixed here with the known-good rules. (1) e7240a (OI-389 U7) refused an unparseable CARDIO MINUTES box at save (minutes_format) instead of saving it as 0; every other box of the same sheet kept the old `tryParse(...) ?? 0`, so the class stayed open there. The same refusal now covers every changed box (number_unreadable), with minutes_format kept first. (2) 3a9c1f (3c-1) wrote an untouched coach-draft weight back through its rounded prefill; the edit sheet's prefill moves to 2 decimals in this unit, which would have rounded a stored 22.679 kg on any save, so the same per-field rule is applied: an unchanged box writes its stored value."
symptom: |
  Edit a saved workout log (receipt Edit, Home View Card, calendar day, Train expanded row): the number boxes allowed `[0-9.]` with no cap, so `1.2.3` or a lone `.` could be typed; at save `double.tryParse(...) ?? 0` made them 0, the set map dropped the field (`if (weight > 0)`), and the sheet said "Workout log updated". A per-set reps of 200 saved although the live path refuses reps above 60. The prefill showed float noise (`fmtDouble` = `toString()`). Found by the number-field inventory (2026-12-14).
concept: workout_log_edit_surface
sot_registry_entry: workout_log_edit_surface
writers:
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "editSheetUpdatesFor (box / wholeBox / durationBox; the three error codes)", line: 1131 }
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "EditLogExerciseRow.fromLog / EditLogSetRow.fromSetDetail (initial text + stored value)", line: 926 }
readers:
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "WorkoutWriteService.editLog (writes the update map; refused rows never reach it)", line: 1374 }
  - { file: lib/core/copy/set_log_copy.dart, method_or_widget: "toFailureCopy / partialSaveCopy (number_unreadable, reps_above_max)", line: 50 }
hive_key_prefix: exlog_
hive_key_formula: "WorkoutWriteService.exlogKey(date, exerciseName); unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/edit_log_number_boxes_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "FilteringTextInputFormatter on an edit-sheet number box", absent: true, scope: "lib/features/train/widgets/edit_workout_log_sheet.dart" }
  - { pattern: "fmtDouble prefill", absent: true, scope: "lib/features/train/widgets/edit_workout_log_sheet.dart" }
proposed_fix: |
  Every number box is the shared `WardNumberInput`, refused never cut: per-set KG and load 4.2, REPS 2.0, seconds 5.0, cardio minutes 3.2, km 3.2; aggregate Sets 2.0, Total Reps 4.0 (a day total; migrations 084/085 let the cloud hold up to 10000), Total Duration (s) 5.0, Duration (min) 3.2, Distance and Load as per set. Next along a row, Done on each row's last box. Weight and km prefill with `formatWeightDisplayValue` (2 decimals). Each box keeps its initial text and the stored value it came from (`EditLogSetRow.initial` / `stored`, `EditLogExerciseRow.aggregateInitial` / `aggregateStored`; duration as stored seconds). At save (`editSheetUpdatesFor`) an UNCHANGED box writes its stored value; a CHANGED box is read with `parseNumberInput` (blank = 0, as before). The row is refused, first match wins: `minutes_format` (a changed cardio minutes box, unchanged rule), `number_unreadable` (any other changed box that is not a number), `reps_above_max` (a changed per-set reps above 60 on a rep-counting type: `repsAboveCeiling`, extracted from `validateSetInputs`, which now calls it). `toFailureCopy` / `partialSaveCopy` map the two new codes; the reps sentence is passed in (`repsTooHighMessage: kRepsTooHighMessage`) because the bound lives in a features file. A legacy reps above 60, or a blank, that is not touched never blocks a save of another field. The four `weight * reps` lines keep their names (hand-fold ban count 4).
  B-pass folds: the weight / km prefill goes through `editLogDecimalPrefill` (2 decimals, but never "0" for a positive value: a 0.004 km still shows "0.004"); the first failed row is recorded as one unit (`EditSheetFirstFailure`: code, type and raw from the same row); a sheet-level test pins the partial line's reps sentence; the `_loadRows` cite starts at its signature (74-83; the parity gate does not check this method shape, confirmed by a deliberately wrong range that passed, so it was read by hand).
  Also fixed while here: the 3c-2a leftover `package:flutter/services.dart` import in `set_input_row.dart` (unnecessary_import info), and stale SoT ranges in the diffed files re-cited by anchor (`_loadRows`, `fromLog`, the save-guard entry, `workingSetCounts`..`finishGuard`).
regression_test_planned: |
  test/contracts/edit_log_number_boxes_behavioral_test.dart (15 tests): 22.679 kg kept on a reps-only edit (box shows 22.68), 5.123 km kept on a minutes-only edit, an aggregate 62.125 kg kept on a sets-only edit, a changed weight read as typed; '.' and '-5' give number_unreadable, a cardio '.' gives minutes_format first, a blank is no error; reps 61 refused and 60 saved, a legacy 75 untouched never blocks, a Total Reps of 120 saves; repsAboveCeiling by type; the live validator's same sentence; both copy functions. test/features/train/edit_sheet_number_boxes_test.dart (widget): KG 2 decimals and REPS 2 digits refused never cut, Next / Done; a lone '.' and reps 61 keep the sheet open with the reason and write nothing. test/features/train/edit_sheet_cardio_test.dart T20 / T30 type '.' (the shared field refuses '12.5.' as typed; fold P2-10).
mutation_proof: |
  B-pass folds (3 more, all red): the sheet's partialSaveCopy call without the reps sentence (1), the prefill showing "0" for a positive value (1), the first failure not kept (1).
  Rule 21, mutated in place with each replacement asserted (count 1) and restored (git diff showed only the intended change after), run against the two new files plus edit_sheet_cardio_test and cardio_duration_distance_writer_to_reader_test, every one red, none a compile error: an unchanged box re-parses its text (3 failures), the unreadable flag dropped (4), the reps rule on untouched boxes (1), the reps rule on every logging type (1), number_unreadable checked before minutes_format (1), KG decimals 2 -> 1 (1), REPS 2 -> 3 digits (1), REPS not the row's last box (1), the prefill back to raw toString (2), partialSaveCopy's new reason dropped (1). The stored cardio seconds rule is a harmless guard (fold P2-D: secondsToMinutesInput round-trips exactly), not mutation-pinned.
impact_analysis: |
  Client only; WorkoutWriteService.editLog and the sync are unchanged. Tests green: the edit-sheet contracts (sets field, edit surface, PR, aggregate reads, hand-fold ban, sets fallback, cardio duration/distance), edit_sheet_cardio_test, edit_sheet_dismissed_mid_save_test, rep_input_validation_test, log_exercise_logic_test. Not verified here: the sheet on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "edit_workout_log_sheet.dart, set_log_copy.dart, log_exercise_logic.dart; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The widget tests read the stored exlog_ row after a refused save: unchanged (weight 60, reps 8)." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "Read from the migration files, not queried live: 084 widens wle_reps_realistic and 085 wls_reps_realistic to reps <= 10000 (085 line 26), so a 4-digit Total Reps fits; no column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1)." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "The editLog payload keys are unchanged." }
---

# Train: editing a workout log saved a typo as nothing

Fixed in number-field 3c-2c. See the frontmatter for the writer, reader, fix, tests and mutation proof.
