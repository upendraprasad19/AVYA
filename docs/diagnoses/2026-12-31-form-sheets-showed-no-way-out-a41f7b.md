---
bug_id: a41f7b
date: 2026-12-31
batch: sheet-close
status: fixed
blast_radius: account
symptom: |
  Body measurements (and the other sheets a person types into) showed no close or back control. Some also left the keyboard over their lower fields.
concept: measurement_surface_hosts
sot_registry_entry: none
writers:
  - { file: lib/features/profile/widgets/body_measurements_sheet.dart, method_or_widget: "BodyMeasurementsSheet.show", line: 36 }
  - { file: lib/features/home/widgets/weight_log_sheet.dart, method_or_widget: "showWeightLogSheet", line: 27 }
readers:
  - { file: lib/shared/widgets/sheet_top_bar.dart, method_or_widget: "SheetTopBar.build", line: 30 }
hive_key_prefix: none
hive_key_formula: "none (screen layout only)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/sheet_close_bar_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "width: 36 drawn handle in a part-1 sheet", absent: true }
proposed_fix: |
  One shared SheetTopBar (handle and close) on each form sheet, above the scroll view; openers use useSafeArea; each sheet reads the keyboard height from its own context (a page inside the tabs reads 0); the three sheets that save while open turn the button off meanwhile; sheets whose fixed rows can exceed a short phone scroll as a whole.
regression_test_planned: |
  test/contracts/sheet_close_bar_test.dart, test/widgets/sheet_top_bar_test.dart
mutation_proof: |
  Breaks run, one red test each: busy dropped on measurements, on the exercise form and on log weight; the measurements bar moved into the scroll view; useSafeArea dropped from one opener; one bar removed; the exercise form's keyboard padding removed; edit macros' and AI edit's keyboard padding removed; the SAVE flag without setState; one opener padding twice; the weight reset after a failed save removed; food search without its short-sheet scroll. The coach form test was run against the previous layout (11 px overflow).
impact_analysis: |
  Sixteen form sheets change their top edge. Closing gives the caller what a swipe down gave. On a sheet under 200 px high the measurements bar scrolls with the form.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "sheet tests, existing sheet tests, analyze" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no request changed" }
recurrence: "Not a recurrence: no earlier diagnosis of a missing close control."
related_bugs: []
---

# a41f7b

The founder opened body measurements from Home and could not see how to leave without saving. The sheets had only a drag handle.
