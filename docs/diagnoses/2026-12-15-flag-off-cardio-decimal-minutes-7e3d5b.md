---
bug_id: 7e3d5b
date: 2026-12-15
batch: number-field 3c-2a (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [6a1c4f, 3a9c1f]
recurrence: "Not a recurrence: OI-389 D2 moved the LIVE path and the capture (`_valuesOf`) to decimal cardio minutes (`cardioMinutesToSeconds`) but left the flag-OFF validator on `int.tryParse`. A grep of docs/diagnoses for '_validateSetInputs' / 'cardio minutes' on 2026-12-15 finds the OI-389 docs, which name the live path only. Same family as a guard updated on one path and not its twin."
symptom: |
  Active workout with `enable_log_exercise_button` OFF (the debug kill switch): the per-set check validated the cardio MIN box with `int.tryParse`, so `12.5` read as empty and the set was refused with 'Enter duration before marking complete', while the live path and the capture accept it. The OFF path also had no bound for timed seconds, cardio minutes or km. Found by the number-field inventory (2026-12-14).
concept: active_workout_set_logging
sot_registry_entry: active_workout_set_logging
writers:
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_validateSetInputs cardio branch (was int.tryParse)", line: 959 }
readers:
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "cardioMinutesToSeconds (the one minutes reader)", line: 39 }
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
  - { pattern: "int.tryParse on the cardio minutes box", absent: true, scope: "lib/features/train/screens/active_workout/exercise_card.dart" }
proposed_fix: |
  The OFF cardio branch reads minutes through `cardioMinutesToSeconds`, as the live path and `_valuesOf` do. The OFF path also refuses what the live path refuses, through three top-level helpers extracted from `validateSetInputs`'s closures (`timedSecondsTooLong`, `cardioMinutesTooLong`, `kmTooFar`, `log_exercise_logic.dart`), never copies: 21601 s, 361 min and 301 km show `kSetSecondsMaxMessage` / `kSetMinutesMaxMessage` / `kSetKmMaxMessage` (`screen.dart` imports `set_log_copy.dart`; `exercise_card.dart` is its part).
regression_test_planned: |
  test/features/train/log_exercise/log_exercise_card_test.dart group 'number-field 3c-2a': flag OFF, 12.5 minutes plus 3 km checks the set; flag OFF refuses 361 cardio minutes, 301 km and 21601 timed seconds with the live messages. The live path (flag ON) keeps its decimal-minutes tests (T32b).
mutation_proof: |
  Rule 21, git archive copy, replacement counts asserted, 11 mutants for 3c-2a, every one red: SEC limit 5 -> 4 (2 failures), REPS 2 -> 3 (1), KG decimals 2 -> 3 (1), last: false on the set row (1), selectAllOnEveryTap ignored in the shared field (2), the set row passing false for a faded box (1), the OFF cardio branch back on int.tryParse (1), the OFF timed bound removed (1), the OFF cardio minutes bound removed (1), the OFF km bound removed (1), the OFF reps message back to the old literal (3).
impact_analysis: |
  Client only. Not verified here: the set row on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "exercise_card.dart OFF branches; log_exercise_logic.dart helpers; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Validation only; no Hive write changed." }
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

# Train (flag OFF): a cardio set of 12.5 minutes could not be marked complete
