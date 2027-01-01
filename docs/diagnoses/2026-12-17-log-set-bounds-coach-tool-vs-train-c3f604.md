---
bug_id: c3f604
date: 2026-12-17
batch: coach-one-rule-b3f
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's logSet tool accepted 61 to 100 reps a set, which Train refuses (its bound is 60), and refused a weight above 500 kg, which Train accepted (it had no weight bound). Train also let a session grow past 20 sets while the tool stops at 20. A user could log through one door what the other refuses.
concept: Rule 25 (coach and app use one rule), OI-604 (part 1 of 2: Train and the coach's logSet tool). The bounds of one logged set stated twice, with different numbers.
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method: "logSetBoundsError / weightAboveCeiling / kLogWeightMaxKg / kLogSetsMax (new, the ONE app rule of a logged set's bounds)", line: 122 }
  - { file: supabase/functions/_shared/log_set_bounds.ts, method: "logSetBoundsError (new, the server port; same name, same messages)", line: 29 }
readers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "validateSetInputs: weight_reps and weighted_bodyweight refuse a weight above the bound (SetFailureKind.outOfRange)", line: 261 }
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_validateSetInputs (the flag-off twin) and the two plus buttons (disabled at kLogSetsMax)", line: 946 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "ActiveWorkoutNotifier.addSet stops at kLogSetsMax", line: 2337 }
  - { file: lib/features/train/widgets/edit_workout_log_sheet.dart, method_or_widget: "editSheetUpdatesFor: a CHANGED per-set weight box above the bound refuses the row (kWeightAboveMaxCode)", line: 1171 }
  - { file: supabase/functions/_shared/tools/workout/logSet.ts, method_or_widget: "the schema's superRefine calls the port with no type; the field-level maximums are removed", line: 21 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<IST date>_<name hash> (written by WorkoutWriteService.logExercise, unchanged: it keeps floors only)"
sync_methods: [none]
restore_methods: [none]
cloud_table: workout_log_exercises
cloud_columns: [reps_completed, weight_kg]
contract_test_path: test/contracts/log_set_bounds_parity_test.dart
related_bugs: [5c9e1a, b8e4d2, 9b4f2e]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The writer logExercise keeps floors only, so restore, edit and heal paths still write a stored value above a bound; the edit sheet checks a CHANGED box only, so a stored 600 kg never blocks a save of another field (tested). The aggregate edit row checks a CHANGED weight box and a CHANGED Sets box (B-pass finding 1); its Total Reps stays a day total. zodToGemini and null_as_absent unwrap ZodEffects and field min/max are not emitted, so the tool's declaration and the frozen goldens are byte-identical (the whole Deno suite is the check). The tool has no logging type, so a timed exercise sent with reps above 60 is now refused where the writer used to drop the reps (stated in the plan). The coach's own doors on the device (Log workout sheet, the dispatcher, the tag draft) are the second PR of OI-604; until it lands they accept what they accepted before, and nothing is confirmed then refused, because the sheet's capture goes to the dispatcher and not through the server tool.
proposed_fix: >
  One pure rule logSetBoundsError in log_exercise_logic.dart (reps 1 to 60 for rep-counting types and an unknown type, weight 0 to 500 kg for weight-carrying types and an unknown type, at most 20 sets), used by the Train live validator, its flag-off twin, addSet and its two buttons, and the edit sheet; a server port of the same name that the logSet schema calls in place of its own maximums. Founder choice asked 2026-12-17 and built as recommended: reps 60, weight 500 kg, 20 sets.
regression_test_planned: >
  supabase/functions/_shared/testdata/log_set_bounds_fixture.json read by supabase/functions/_shared/log_set_bounds_test.ts (the port, and every null-type case through the real logSet schema) and test/contracts/log_set_bounds_parity_test.dart (the app rule and the live validator); test/contracts/edit_log_number_boxes_behavioral_test.dart (changed and unchanged weight box, the copy); test/contracts/active_workout_set_logging_behavioral_test.dart (addSet stops at 20); test/contracts/rep_input_validation_test.dart (the twin and the buttons, presence only). MUTATION PROOF (self-attested, thirteen mutants, each applied once with a match count of 1, run, restored; no compile error): port reps max 100 (9 red), port weight check dropped (7), the tool's refine neutered (7), the Dart rule's weight check dropped (4), sets max 21 (3), a null type skipping reps (5), the live validator's weight line dropped (1), its added-load line dropped (1), addSet's cap dropped (1), the edit sheet's changed-only guard dropped (1), its refusal dropped (1), the twin's weight line dropped (1), a plus button enabled at the maximum (1). B-pass 337815f99 fold (eight more, each red): the TS reps types losing weighted_bodyweight, the tool's hint dropped, the edit sheet's per-set check ignoring the type, the aggregate weight guard dropped, the aggregate sets guard neutered and applied to an unchanged box, a plus button off by one, canAddSet off by one.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the rule, the Train live and flag-off validators, addSet and the edit sheet; analyze clean on the touched folders." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no stored shape changes; the writer and its floors are untouched, a stored value above a bound stays readable and editable (edit sheet test)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 16:34 IST from the merge commit 81db3a830 (PR #549): ai-proxy v143; the live files equal the merge commit file for file and the function answers its own 401 to an anon bearer. Rollback point: v142 (71ba3feb7), confirmed live before the deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture holds the app rule and the server port equal, and runs the tool's real schema." }
impact_analysis: >
  A coach log of 61 to 100 reps a set is now refused with the app's sentence, as Train refuses it. Train refuses a weight above 500 kg and stops at 20 sets. Nothing stored changes.
---

# Log set bounds: the coach tool and Train use one rule (OI-604, part 1)

See the front matter.
