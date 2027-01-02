---
bug_id: 4d7ae1
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  The coach could not use "Running" or "barbell row": a swap and a template were refused, a log was stored under the typed words with no library exercise behind it.
concept: custom_exercises_mutations
sot_registry_entry: custom_exercises_mutations
writers:
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method_or_widget: "_executeLogSet", line: 444 }
readers:
  - { file: lib/core/services/swap_service.dart, method_or_widget: "SwapService.coachExerciseByName", line: 254 }
  - { file: lib/features/ai_coach/services/coach_exercise_name.dart, method_or_widget: "coachExerciseRow", line: 15 }
hive_key_prefix: exlog_
hive_key_formula: "exlog_<date>_<name hash>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/coach_everyday_names_behavioral_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a second copy of the rule", absent: true }
proposed_fix: |
  One list of everyday names (common_exercise_names.dart), asked last by the one lookup. The four places that looked a name up by id alone use that lookup too, and a log stores the id and name of the row it found. An unknown name in a swap or a template is answered with up to three close ones; nothing is picked by similarity. The draft card (tag path) uses the same name and id (coachLogExercise), so one exercise is one row whichever door logged it (code review P1). The exercise of the day's own plan comes first, under the plan's name for it, or a day whose plan has an older spelling would not count it (review F1); an exercise swapped out of the day counts by its old name there, and a run stays a run under a name the library no longer has (second look D1, D2). A plural finds the exercise of that name (singularExerciseKey).
regression_test_planned: |
  test/contracts/coach_everyday_names_behavioral_test.dart
mutation_proof: |
  Everyday step out: 6 tests red. Typed text stored as the id: 3. Swap "from" by word only: 1. No suggestion: 1. Rows that are no exercise offered: 1. The draft's own words kept: 1. The draft compared by its words: 1. No singular step: 1. The draft without the id: 1 (coach_draft_bounds_behavioral_test.dart).
impact_analysis: |
  Real names, aliases and own exercises still win (they are asked first). Logs already stored under typed words stay as they are.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze" }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "no function read here" }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "payload and response keys unchanged" }
recurrence: "Recurrence of d7a3e9 (names the coach sends): its lookup knew names and aliases only, and four readers did not use it."
related_bugs: [d7a3e9]
---

# 4d7ae1
