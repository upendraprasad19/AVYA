---
bug_id: b7d4e1
date: 2026-12-30
batch: today-pill-select (founder observation)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [2c9f7a]
recurrence: "Not a recurrence. 2c9f7a added the TODAY pill as a scroll-only control; the missing half is the selection."
symptom: |
  On the Train week strip, with another week selected and the strip scrolled away, tapping TODAY scrolled back to the present phase but left the other week selected, so the user had to find the present week and tap it.
concept: hold_week_marker
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/train/widgets/week_selector.dart, method_or_widget: "_goToPresent: invalidates selectedWeekProvider and collapses expandedDayProvider", line: 118 }
readers:
  - { file: lib/features/train/screens/train/screen.dart, method_or_widget: "_buildContent watches selectedWeekProvider and pastWeekSelectionProvider", line: 134 }
  - { file: lib/features/train/widgets/week_selector.dart, method_or_widget: "weekChipLit: which W chip is gold", line: 779 }
hive_key_prefix: not_applicable
hive_key_formula: not_applicable
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/features/train/week_selector_hold_marker_test.dart
ist_handling: []
provider_invalidations: [selectedWeekProvider]
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: in-memory view state only."
forbidden_patterns_checked:
  - { pattern: "onTap: _scrollToCurrent on the TODAY pill", absent: true }
proposed_fix: |
  The pill calls _goToPresent: invalidate selectedWeekProvider (back to the calendar week, unpicked, so a hold still lights only today's H chip; pastWeekSelectionProvider watches it and clears), collapse the open day row, then scroll as before.
regression_test_planned: |
  test/features/train/week_selector_hold_marker_test.dart, "the TODAY pill selects the present week": real WeekSelector at 360 dp, W1 picked, a past week set, a day row open, strip dragged away, pill tapped.
mutation_proof: |
  Rule 21: the new test was run against the unfixed widget and failed (week 1 where 3 was expected).
impact_analysis: |
  One widget, display state only. The scroll on open (initState) is unchanged and selects nothing.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "week_selector.dart; widget test red before, green after." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored." }
---

# TODAY pill scrolls without selecting the present week
