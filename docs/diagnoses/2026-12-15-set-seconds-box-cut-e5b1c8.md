---
bug_id: e5b1c8
date: 2026-12-15
batch: number-field 3c-2a (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [6a1c4f, 3a9c1f]
recurrence: "Same class as 6a1c4f (custom food, 3b): a formatter that CUTS input (LengthLimitingTextInputFormatter) silently changes the number. A grep of docs/diagnoses for 'LengthLimiting' / 'SEC box' on 2026-12-15 finds no earlier entry for the set row. Not a recurrence of a set-row bug."
symptom: |
  Active workout, a timed exercise: the SEC box took at most 4 characters (`LengthLimitingTextInputFormatter(4)`) while a set may last `kMaxSetDurationSec` = 21600 s (6 hours, `workout_write_service.dart:85`). Typing `10800` (3 hours) kept `1080` (18 minutes) with no sign. The weight box took any `[0-9.]` up to 6 characters (a second dot passed). Found by the number-field inventory (2026-12-14).
concept: active_workout_set_logging
sot_registry_entry: active_workout_set_logging
writers:
  - { file: lib/features/train/widgets/set_input_row.dart, method_or_widget: "_compactInput (was LengthLimitingTextInputFormatter(4) / allow [0-9.] x6; now WardNumberInput with _limits)", line: 258 }
readers:
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_valuesOf (captures the box text for the set)", line: 854 }
  - { file: lib/features/train/services/log_exercise_logic.dart, method_or_widget: "validateSetInputs (timed bound kMaxSetDurationSec)", line: 122 }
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
  - { pattern: "LengthLimitingTextInputFormatter on a set box", absent: true, scope: "lib/features/train/widgets/set_input_row.dart" }
proposed_fix: |
  Every set box is the shared `WardNumberInput` with per-box limits, refused never cut (`SetInputRow._limits`): KG 4.2, REPS 2.0 (the app's bound is 60), SEC 5.0 (21600), MIN 3.2 (360), KM 3.2 (300); `last: true` on every box (Done unfocuses, as before; Next would jump to buttons or the card behind). A FADED box (the app's prefill) keeps selecting all on every tap through the shared field's new `selectAllOnEveryTap`; a typed box follows the shared rule (the focusing tap selects all, a second tap places the caret). Cloud caveat: the per-set cloud CHECK is still 0..3600 and the push clamps a set's duration to 3600 (`sync_workout.dart`), so a 3-hour set saves locally and restores as 1 hour on a new device until OI-391; this fix does not change the cloud.
regression_test_planned: |
  test/features/train/log_exercise/log_exercise_card_test.dart group 'number-field 3c-2a': the SEC box holds 10800 and refuses a 6th digit; REPS takes 2 digits and KG 2 decimals; a blocked LOG focuses the failing box with its text selected. test/widgets/wardroom/ward_number_input_test.dart: selectAllOnEveryTap selects all on a second tap.
mutation_proof: |
  Rule 21, git archive copy, replacement counts asserted, 11 mutants for 3c-2a, every one red: SEC limit 5 -> 4 (2 failures), REPS 2 -> 3 (1), KG decimals 2 -> 3 (1), last: false on the set row (1), selectAllOnEveryTap ignored in the shared field (2), the set row passing false for a faded box (1), the OFF cardio branch back on int.tryParse (1), the OFF timed bound removed (1), the OFF cardio minutes bound removed (1), the OFF km bound removed (1), the OFF reps message back to the old literal (3).
impact_analysis: |
  Client only. Not verified here: the set row on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "set_input_row.dart on WardNumberInput; ward_number_input.dart selectAllOnEveryTap; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "The set row writes no Hive key itself." }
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

# Train: a set's seconds box cut 10800 to 1080
