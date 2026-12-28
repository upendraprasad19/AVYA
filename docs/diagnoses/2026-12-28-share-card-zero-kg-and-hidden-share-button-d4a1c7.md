---
bug_id: d4a1c7
date: 2026-12-28
batch: first-month-1a
status: fixed
tier: s_fix
blast_radius: feature
symptom: |
  A bodyweight session's share card shows "0 kg VOLUME", its set chips read "0 kg × 10 reps" or "+0 kg × 10 reps", and Home's done card says "0 kg vol". A long workout pushes DISPATCH TO INSTAGRAM / WHATSAPP below the fold of the receipt sheet.
concept: workout_receipt_rendering
sot_registry_entry: workout_receipt_rendering
writers:
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "logExercise (the exlog row; a set with no weight stores none or 0)", line: 147 }
readers:
  - { file: lib/features/train/widgets/workout_receipt_card.dart, method_or_widget: "_buildSummaryRow, exerciseDetail", line: 850 }
  - { file: lib/shared/widgets/wardroom/ward_set_chips.dart, method_or_widget: "WardSetChips._perSetLabel", line: 95 }
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "done state bestLiftLine", line: 401 }
  - { file: lib/features/train/widgets/workout_receipt_sheet.dart, method_or_widget: "build (one scroll view held card and buttons)", line: 36 }
hive_key_prefix: exlog_ (read only)
hive_key_formula: "unchanged: WorkoutWriteService.exlogKey"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/first_month_share_card_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: a pure render of data the screen already holds."
forbidden_patterns_checked:
  - { pattern: "'0 kg' printed for a set or a session with no weight", absent: true }
proposed_fix: |
  WorkoutReceiptData.headlineStat picks kilos, else total reps, else total time, else no box. Chips and exerciseDetail drop the weight part when there is none. Home's line prints only above 0. The receipt sheet scrolls only the card; the buttons stay below it.
regression_test_planned: |
  test/contracts/first_month_share_card_behavioral_test.dart.
mutation_proof: |
  Eight breaks, one at a time, each turned the test file red (2026-12-28): the record condition back to isPr (2 failed), headlineStat always volume (2), cardio and distance reps counted (1), "0 kg" back in the weight_reps chip (1), "+0 kg" back in the weighted_bodyweight chip (1), "+0kg" back in exerciseDetail (1), Home's guard back to non-null (1), the card and buttons back in one scroll view (1).
impact_analysis: |
  Display only. The set chips are also drawn by the exercise preview sheet and the LOGGED IN CHAT card, which get the same text. A session with weights is drawn as before.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "new test file green; 435 receipt, chip and Home card tests green." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored differently." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Not a recurrence: grepped docs/diagnoses/INDEX.md for receipt, share card and volume; none is about a zero weight or the button position."
related_bugs: []
---

# d4a1c7 - share card printed zero kilos and hid the share button

The card assumed every session has weight and put the share button inside the card's scroll view. Both are display faults fixed where they are drawn.
