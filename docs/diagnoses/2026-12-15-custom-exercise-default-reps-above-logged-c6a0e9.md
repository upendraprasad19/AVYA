---
bug_id: c6a0e9
date: 2026-12-15
batch: OI-689 (founder call 2026-12-15, cap at 60; plan docs/plans/oi-689-coach-reps-60.md v2)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [9b4f2e, e6a2d4]
recurrence: "Rule 25 class (coach and app with two numbers): 9b4f2e made the custom-exercise sheet use the coach tool's own bounds, which exposed that the tool's reps top (100, set 2026-04-19 in 962e1a62d, before e6a2d4 gave logged sets their 1..60 rule on 2026-05-12) was never reconciled with the logged-set rule. Known-good fix applied: one number, pinned by a parity test on both sides. Not a recurrence of an earlier escape of this exact pair (grep of docs/diagnoses for defaultReps / repsMax finds only 9b4f2e)."
symptom: |
  The coach's createCustomExercise tool (and, since 3c-2d, the app's custom-exercise sheet) accepted a default of up to 100 reps, while a logged set of a rep-counting type refuses more than 60 (kLogRepsMax). An exercise created with 80 default reps prefilled a value its LOG button then refused ("Reps must be ≤ 60 per set. Typo?").
concept: train_number_field_bounds
sot_registry_entry: train_number_field_bounds
writers:
  - { file: supabase/functions/_shared/tools/workout/createCustomExercise.ts, method_or_widget: "schema defaultReps (zod max)", line: 44 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise (customExerciseDefaultsError)", line: 1347 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_CreateCustomExerciseSheetState._saveOnce", line: 374 }
readers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "repsAboveCeiling (kLogRepsMax)", line: 110 }
  - { file: lib/features/train/screens/active_workout/swap_sheets.dart, method_or_widget: "swap prefill from default_reps", line: 201 }
hive_key_prefix: custom_exercise_
hive_key_formula: "custom_exercise_<millisSinceEpoch> (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/custom_exercise_bounds_parity_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "defaultReps .max(100)", absent: true, scope: "supabase/functions/_shared/tools/workout/createCustomExercise.ts" }
  - { pattern: "repsMax: 100", absent: true, scope: "lib/core/services/custom_exercise_rules.dart" }
proposed_fix: |
  One number: the tool's `defaultReps` `.max(60)`; `kCustomExerciseDefaultBounds.repsMax` 60 (its message reads the record); the parity test adds `repsMax == kLogRepsMax`, so the tool, the record and the logged-set rule are pinned together. The Default Reps box formatter's base drops 3 -> 2 digits (a legacy longer value keeps its own count; deletion always accepted). Stored rows are never bounded on read, restore or an untouched edit, so a legacy 80 saves untouched; a changed reps box is checked against 60. Deploy order: ai-proxy first (EF stricter than the app refuses nothing), then the merge.
regression_test_planned: |
  test/contracts/custom_exercise_bounds_parity_test.dart (new: default reps top == kLogRepsMax); test/contracts/custom_exercise_defaults_bounds_behavioral_test.dart (edges 60 / 61, the writer stores 60 and refuses 61, a legacy 80 untouched saves and edited to 70 is refused, the formatter 2 digits with legacy counts and backspace); supabase/functions/_shared/tools/__tests__/createCustomExercise_test.ts (60 accepted, 61 refused).
mutation_proof: |
  Rule 21, mutated in place with each replacement asserted (count 1) and restored (git diff after showed only the intended changes), none a compile error: the record repsMax 60 -> 61 (5 Dart tests red, the parity test among them); the tool .max(60) -> .max(61) (1 Dart parity test red, 1 Deno test red); the formatter base back to 3 (1 test red).
impact_analysis: |
  The coach can no longer create a custom exercise whose default reps exceed 60; the app sheet refuses the same with "Default reps: 1 to 60, like 10 or 8-12." Existing custom tests green (25 across the three custom-exercise files; Deno 12). The coach's logSet tool still accepts reps up to 100 (OI-604, unchanged). Not verified here: the sheet on a phone (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "custom_exercise_rules.dart, create_custom_exercise_sheet.dart; targeted tests green; flutter analyze clean of warnings." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The writer test reads customBox after a refused 61 (nothing stored) and a stored 60." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1); stored values are never re-checked." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: fixed_in_this_batch, evidence: "createCustomExercise.ts bundled only by ai-proxy; deno check of ai-proxy clean; deploy needs the founder's per-action go and is recorded in the PR." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "The Gemini declaration carries no min/max (parity_texts_pre_3d_iii.json), so the prompt is unchanged." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The dispatcher (tool_dispatcher.dart:661) passes defaultReps to createCustomExercise, which applies the same 60; with the EF deployed first, no zod-accepted coach call is refused by the app." }
---

# Coach and app: a custom exercise's default reps top out at 60

The coach tool's 100 predates the app's 1..60 logged-set rule and was never reconciled; 3c-2d copied it into the app to keep one rule, which made the gap visible (OI-689). The founder chose 60. The tool, the app's record and the logged-set rule now share one number, pinned by the parity test.
