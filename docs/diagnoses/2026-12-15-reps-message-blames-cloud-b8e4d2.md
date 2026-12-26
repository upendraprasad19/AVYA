---
bug_id: b8e4d2
date: 2026-12-15
batch: number-field 3c-2a (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [6a1c4f, 3a9c1f]
recurrence: "Not a recurrence of a copy bug: a grep of docs/diagnoses for 'Cloud rejects' on 2026-12-15 finds only e6a2d4 (2026-05-12), which wrote the message when migration 060 capped reps at 60; migrations 084/085 later allowed up to 10000 and the message was never updated (a stated reason outliving its cause)."
symptom: |
  Active workout: reps above 60 showed 'Reps must be ≤ 60 per set. Typo? Cloud rejects values above this.' The cloud accepts up to 10000 since migrations 084/085; 1..60 is the app's own rule. The same string lived twice (`kRepsTooHighMessage` and a verbatim copy on the flag-OFF path). Found by the number-field inventory review (2026-12-14).
concept: active_workout_set_logging
sot_registry_entry: active_workout_set_logging
writers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "kRepsTooHighMessage", line: 94 }
readers:
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_validateRepsBound (flag OFF; was a verbatim copy)", line: 930 }
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "validateSetInputs reps (live path)", line: 122 }
hive_key_prefix: not_applicable
hive_key_formula: "session state; the exlog_ write is unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/features/train/log_exercise/log_exercise_card_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "Cloud rejects", absent: true, scope: "lib/" }
proposed_fix: |
  One message, `kRepsTooHighMessage` = 'Reps must be ≤ 60 per set. Typo?' (the bound stays 60), used by both paths; the stale migration-060 comments now say the bound is the app's own. The pins are repointed, never loosened: `log_exercise_logic_test.dart` asserts the OFF window returns `kRepsTooHighMessage` and that 'Cloud rejects' is gone; `rep_input_validation_test.dart` asserts the OFF path returns the constant and the constant still says 'Reps must be ≤ $kLogRepsMax per set'.
regression_test_planned: |
  test/features/train/log_exercise/log_exercise_card_test.dart: flag OFF, 61 reps shows kRepsTooHighMessage and no 'Cloud rejects'; test/features/train/log_exercise/log_exercise_logic_test.dart parity; test/contracts/rep_input_validation_test.dart.
mutation_proof: |
  Rule 21, git archive copy, replacement counts asserted, 11 mutants for 3c-2a, every one red: SEC limit 5 -> 4 (2 failures), REPS 2 -> 3 (1), KG decimals 2 -> 3 (1), last: false on the set row (1), selectAllOnEveryTap ignored in the shared field (2), the set row passing false for a faded box (1), the OFF cardio branch back on int.tryParse (1), the OFF timed bound removed (1), the OFF cardio minutes bound removed (1), the OFF km bound removed (1), the OFF reps message back to the old literal (3).
impact_analysis: |
  Client only. Not verified here: the set row on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "log_exercise_logic.dart and exercise_card.dart; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Copy only." }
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

# Train: the reps limit message blamed the cloud
