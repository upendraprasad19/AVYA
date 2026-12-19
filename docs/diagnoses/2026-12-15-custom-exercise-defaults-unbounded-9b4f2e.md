---
bug_id: 9b4f2e
date: 2026-12-15
batch: number-field 3c-2d (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [d5c2e8, f2a6c8, 5c9e1a, 6a1c4f]
recurrence: "Same class as 5c9e1a / 6a1c4f (an input path that saves a number it should refuse or changes it silently): here the custom exercise sheet saved any number (int.tryParse ?? 3 / ?? 30, reps any text) and the create writer had no bound. The known-good rule (refuse, never cut; one home per bound; changed fields only on an edit) is applied. The create door itself is d5c2e8's one path, kept: the bound lives there for both doors. A grep of docs/diagnoses on 2026-12-15 for custom exercise + default_sets / bound finds no earlier bounds entry."
symptom: |
  Create or edit a custom exercise: Default Sets took `int.tryParse(...) ?? 3` with no bound, so 0 or 99 sets saved (readers cast plainly: exercise_selector.dart:954 / :1071, session_estimate.dart:114, so a stored 0 means 0 sets); Default Duration took `?? 30` with no bound; Default Reps took any text. The coach's createCustomExercise tool already bounds these (sets 1..10, reps 1..100, duration 5..3600 s), so the app and the coach disagreed (rule 25). A refused create (duplicate name) showed a snackbar that sits behind the modal sheet. Found by the number-field inventory (2026-12-14).
concept: train_number_field_bounds
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise (refuses with invalid_input via customExerciseDefaultsError)", line: 1347 }
  - { file: lib/features/train/widgets/create_custom_exercise_sheet.dart, method_or_widget: "_CreateCustomExerciseSheetState._saveOnce (checks first, inline)", line: 365 }
readers:
  - { file: lib/shared/repositories/plan_engine/exercise_selector.dart, method_or_widget: "repeat-pin rebuild (default_sets as int?)", line: 954 }
  - { file: lib/shared/repositories/plan_engine/session_estimate.dart, method_or_widget: "custom sets read (default_sets as int?)", line: 114 }
hive_key_prefix: custom_exercise_
hive_key_formula: "custom_exercise_<millisSinceEpoch> (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/custom_exercise_defaults_bounds_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "int.tryParse(_setsCtrl.text) ?? 3 with no bound", absent: true, scope: "lib/features/train/widgets/create_custom_exercise_sheet.dart" }
  - { pattern: "a create refusal shown in a snackbar behind the sheet", absent: true, scope: "lib/features/train/widgets/create_custom_exercise_sheet.dart" }
proposed_fix: |
  One record `kCustomExerciseDefaultBounds` (lib/core/services/custom_exercise_rules.dart, pure, beside the other custom-exercise rules; not in workout_repository.dart, whose `old['default_duration_secs']` read tripped Gate 19's exlog heuristic): the coach tool's own numbers (rule 25), pinned equal to the tool's zod schema by `test/contracts/custom_exercise_bounds_parity_test.dart` (reads the .ts code with tsCodeOnly, anchors on each field, fails loudly on no match), with a `test:` row in docs/architecture/coach-one-rule.md. `customRepsTextError` (blank fine; N or N-M, each 1..100, M >= N) and `customExerciseDefaultsError(old, edited)` (checks only fields whose value differs from the stored row; reads the cloud twin `default_duration_secs`). CREATE: the writer refuses with `CreateCustomExerciseException('invalid_input', <message>)` for both doors (the coach dispatcher already passes it through); the sheet checks the same rule first. EDIT: the sheet checks changed fields only, so a legacy 12-set exercise saves when only its sharing changes; `upsertCustomExercise` and the restore are unchanged. Sheet fields: Default Sets `WardNumberInput` 2.0 (hint `3 if empty`), Default Duration 4.0 (hint `30 s if empty`), Default Reps a text keyboard through `CustomRepsInputFormatter` (N, N-, N-M, 3 digits each, never stricter than the old text, any pure deletion accepted so a legacy `AMRAP` can be backspaced); Next / Done by the last box shown. The live limit is stated under Default Reps (`Logged sets allow up to 60`); the 100 vs 60 gap is OI-689 for the founder (an Edge Function change). Every create refusal (bounds, duplicate name, write failure) shows inside the sheet (`_showError`), never a snackbar behind it.
regression_test_planned: |
  test/contracts/custom_exercise_defaults_bounds_behavioral_test.dart (9): customRepsTextError cases; customExerciseDefaultsError on create (each bound, inclusive) and edit (an unchanged legacy value never blocks, the cloud twin key, a changed field checked); CustomRepsInputFormatter (N / N- / N-M, 3 digits, legacy backspace, never stricter); planTopReps / planRepsPrefill / SessionBudget.longEffortWorkSeconds on 8-12 and 100; the writer refuses 11 sets, 101 reps, 12-8, 3601 s with invalid_input and stores nothing, and stores the edges and 8-12. test/contracts/custom_exercise_bounds_parity_test.dart (4). test/features/train/custom_exercise_sheet_bounds_test.dart (widget, 7): sets refuse a 3rd digit, Next / Done, the hint and the live limit line, the reps formatter wired; 12-8 and 11 sets refused inside the sheet with nothing stored; a duplicate name inside the sheet, no snackbar; 8-12 / 4 stored as typed; a legacy 12-set row saves on a sharing-only edit and refuses 11.
mutation_proof: |
  Rule 21, mutated in place with each replacement asserted (count 1) and restored (git diff showed only the intended change after), run against the three new test files, every one red, none a compile error: the writer bound removed (1 failure), the sheet's edit check removed (1), every field checked with no changed test (2), a reversed range accepted (3), setsMax 10 -> 11 (6, the parity test among them), the create refusal back to a snackbar (1), the formatter refusing deletions (1), the formatter's limit fixed at 3 (1), Default Sets 2 -> 3 digits (1), the reps formatter unwired from the sheet (1), the cloud twin key ignored (1), the live-limit line removed (1). The sheet's CREATE pre-check alone is not mutation-pinned: the writer's backstop gives the same message inline (an equivalent outcome by design, plan fold P2-7). B-pass folds (docs/reviews/number-field-3c-2d-bpass.md), each mutated the same way and red: blank Default Sets read as 0 instead of the hint's 3 (1 failure), the hidden reps box still checked after a switch to Timed (1), no error clear on a number-box change (1), no error clear at save start (1), the edit compare without trim (1); the create refusal to a snackbar and the sheet edit check removed stay red on the taller test view (1 each).
impact_analysis: |
  Client only; the coach tool is unchanged (its numbers are the source). Existing custom exercise tests green (213: name rule, writer to reader, duration key convergence, muscle vocabulary, switch reads, delete sheet, picker wiring, swap sheets, and every test calling createCustomExercise); coach_one_rule_registry_test green with the two new rows. Not verified here: the sheet on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "workout_repository.dart, create_custom_exercise_sheet.dart; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The writer and sheet tests read customBox after a refused create (empty) and a legacy edit (sets 12 kept)." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed; the restore path is never bounded." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1)." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: verified, evidence: "Read from the repo, not the deployed bundle: createCustomExercise.ts defaultSets 1-10, defaultReps 1-100, defaultDurationSeconds 5-3600 (pinned by the parity test); no Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The coach door passes the tool's numbers into createCustomExercise (tool_dispatcher.dart), and the dispatcher already maps invalid_input; the bounds are equal, so no coach call that zod accepts is refused." }
---

# Train: a custom exercise saved any number for its defaults

Fixed in number-field 3c-2d. See the frontmatter for the writer, reader, fix, tests and mutation proof.
