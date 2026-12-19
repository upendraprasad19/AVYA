---
bug_id: 7b3d9e
date: 2026-12-14
batch: number-field 3c-0 (founder 2026-12-14, research on every number field; found by the field inventory)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [e6a2f8]
recurrence: "Recurrence class: a fixture seeded with the READER's type hides drift (memory feedback_fixture_seeded_with_readers_key_hides_drift; 3a, `name` vs `exercise_name`). The crash entered with the sheet's structured capture; the fixtures of e6a2f8 (2026-09-22, the completed-day state of this sheet) and compass_redesign_test seeded `'reps': 8`, an int, while every writer of schedule_ exercises stores text. A grep of docs/diagnoses for log_workout_sheet / LogWorkoutSheet (2026-12-14) finds e6a2f8 and e8f4a3 (moved rows), neither about the reps type."
symptom: |
  AI Coach > Log workout: on any day with a planned workout the sheet threw `type 'String' is not a subtype of type 'num?' in type cast` from `initState` (`_load`), so the coach's structured workout logging could not open on exactly the days it exists for. Reproduced in a widget test seeded through `PlannedExercise.toMap` (2026-12-14). Found by the number-field inventory, not reported by a user (pre-launch).
concept: scheduled_workouts_mutations
sot_registry_entry: scheduled_workouts_mutations
writers:
  - { file: lib/shared/repositories/plan_engine/models.dart, method_or_widget: "PlannedExercise.toMap: 'reps': reps (final String reps)", line: 222 }
readers:
  - { file: lib/features/ai_coach/widgets/log_workout_sheet.dart, method_or_widget: "_load: was (m['reps'] as num?), now planRepsText(m['reps'])", line: 137 }
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_initControllers / reps fallbacks: planRepsPrefill(exercise.reps) ?? 8 (unchanged results)", line: 288 }
hive_key_prefix: "schedule_"
hive_key_formula: "schedule_<istDateStr(date)>.exercises[] (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/log_workout_sheet_completed_day_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not involved: a read of the current session's schedule row."
forbidden_patterns_checked:
  - { pattern: "a num cast of a schedule exercise's reps (m['reps'] as num?) in the coach sheet", absent: true, scope: "lib/features/ai_coach/widgets/log_workout_sheet.dart" }
proposed_fix: |
  The sheet reads each plan field with a pure reader that takes a number OR text and never throws: `planRepsText` (through `planRepsPrefill`, the Train card's own rule, moved from its private `_parseRepsMidpoint` to `log_exercise_logic.dart`: a range is its midpoint, a plain number itself, other text null, so a plank or `AMRAP` row starts with a blank box instead of 8), `planSetsText`, and `planWeightText` (the app's weight text, `formatWeightDisplayValue`, moved to `lib/core/utils/weight_text.dart`; no `27.900000000000002`; 0 or no weight is blank). The Train card calls `planRepsPrefill(...) ?? 8`, so every Train result is unchanged (`6-AMRAP` still 9). Every hand-written int-reps fixture feeding this sheet is reseeded in the writer's shape (`PlannedExercise.toMap` or text).
regression_test_planned: |
  test/widgets/log_workout_sheet_completed_day_test.dart (behavioural, real Hive): a planned day seeded through `PlannedExercise.toMap` with reps "8-12", "10" and "AMRAP" opens the form with no exception, boxes 4/10/62.25, 3/10/blank, 2/blank/blank; pure tables for the three readers. test/train/plan_reps_prefill_test.dart: the moved rule's results, including the Train `?? 8`. test/widgets/compass_redesign_test.dart fixtures reseeded as text (21 tests green).
mutation_proof: |
  Rule 21, in a git archive copy, each replacement asserted to hit once: the num cast restored for reps (2 red), unparseable reps returning 8 (3 red), the weight read back to `toString()` (1 red). The sets reader replaced by a num cast survived: the writer stores sets as an int, so that mutant does not change behaviour on any writer's row (equivalent).
impact_analysis: |
  Client only. The coach's Log workout sheet opens on planned days again; prefills are the plan's own numbers. The Train card's prefills are unchanged. Not verified here: the sheet on a device (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "log_workout_sheet.dart, log_exercise_logic.dart, exercise_card.dart, weight_text.dart; the sheet, prefill, weight-format and compass tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Every writer of schedule_ exercises stores reps as text (models.dart toMap; swap_service.dart:833; template_service.dart:363; sync_workout.dart:2266, 2871; workout_repository.dart:1565, per the plan review); the test seeds the writer's shape into a real Hive box." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Read path only." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "The log_set intents the sheet submits are unchanged." }
---

# Coach Log workout sheet: crashed on every planned day

The plan writer stores reps as text (`"8-12"`); the sheet cast it to a number
in `initState`. The sheet now reads each plan field as a number or text with
the Train card's own reps rule, and the fixtures use the writer's shape.
