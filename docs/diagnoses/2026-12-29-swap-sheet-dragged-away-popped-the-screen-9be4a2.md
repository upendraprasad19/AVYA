---
bug_id: 9be4a2
date: 2026-12-29
batch: first-month-1d2
status: fixed
blast_radius: platform
symptom: |
  A day-swap sheet closed while its swap was still writing popped the screen under it when the write finished (the sheet is still mounted while it slides out). Affects the Train picker, the Train drag confirm sheet and the new Move day sheet; found by code review, not reported by a user.
concept: day_swap_engine
sot_registry_entry: day_swap_engine
writers:
  - { file: lib/features/train/widgets/move_day_sheet.dart, method_or_widget: "_move", line: 145 }
  - { file: lib/features/train/widgets/swap_picker_sheet.dart, method_or_widget: "_onSwap", line: 220 }
  - { file: lib/features/train/widgets/swap_confirm_sheet.dart, method_or_widget: "_onSwap", line: 171 }
readers:
  - { file: lib/features/train/providers/day_swap_provider.dart, method_or_widget: "DaySwapController.swap", line: 57 }
hive_key_prefix: schedule_
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/first_month_move_day_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: route handling only."
forbidden_patterns_checked:
  - { pattern: "a sheet popping itself after an await on mounted alone", absent: true }
proposed_fix: |
  Pop only while the sheet's route is current. Move day also blocks back and Keep while it writes, and says so when the day can no longer move.
regression_test_planned: |
  test/contracts/first_month_move_day_behavioral_test.dart: one "closed while it moves" case per sheet, the busy-dismiss case, the past-midnight case.
mutation_proof: |
  Six breaks (the route check in each of the three sheets, canPop true, Keep live, no line past midnight), each turned a test red (2026-12-29).
impact_analysis: |
  A swap that finishes with its sheet on top behaves as before.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "17 tests green; six breaks red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No write changed." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Grepped docs/diagnoses for a popped-screen-after-await; no earlier instance of this shape."
related_bugs: []
---

# 9be4a2 - a swap sheet dragged away popped the screen under it

`mounted` stays true while a sheet slides out. The pop now also asks that the sheet is the top route.
