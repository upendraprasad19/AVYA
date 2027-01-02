---
bug_id: c3a7e9
date: 2026-12-31
batch: training-check-fixes
status: fixed
blast_radius: feature
symptom: |
  Founder, web, 2026-12-31: swapping a Push Up, the search for "Farmers Carry" showed nothing until the chip was set to All.
concept: exercise_name_unique_in_day
sot_registry_entry: exercise_name_unique_in_day
writers:
  - { file: lib/features/train/widgets/exercise_swap_sheet.dart, method_or_widget: "initState picks the chip of the outgoing exercise", line: 82 }
readers:
  - { file: lib/features/train/services/picker_narrowing.dart, method_or_widget: "narrowPickerRows", line: 16 }
  - { file: lib/features/train/widgets/exercise_swap_sheet.dart, method_or_widget: "_filtered", line: 117 }
  - { file: lib/features/train/screens/active_workout/exercise_picker_sheet.dart, method_or_widget: "_applyFilter", line: 56 }
hive_key_prefix: none
hive_key_formula: "not a stored value"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/widgets/picker_chip_narrows_search_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "a second narrowing rule in one of the two sheets", absent: true }
proposed_fix: |
  With a search typed the chip only orders: its matches first, the others under IN OTHER CATEGORIES. The count line is gone.
regression_test_planned: |
  picker_narrowing_test.dart, picker_chip_narrows_search_test.dart (swap sheet), exercise_name_unique_screen_test.dart (add sheet, whole screen).
mutation_proof: |
  Each guard is broken once on GitHub (remote_mutants); the verdicts stand in docs/plans/training-check-fixes.md section 7.
impact_analysis: |
  Replaces the founder decision of 2026-12-10 (search AND chip narrow, with a count line). Without a search nothing changes. A taken row stays dead.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "analyze and targeted tests green" }
recurrence: "Second look at the same rule: until 2026-12-10 a search ignored the chip; then the chip narrowed it and a grey line counted the rest, which was not noticed."
related_bugs: []
---

# c3a7e9

The app itself had set the chip, so the empty list read as "this exercise is not in the app".
