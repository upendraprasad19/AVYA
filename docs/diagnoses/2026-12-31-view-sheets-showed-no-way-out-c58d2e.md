---
bug_id: c58d2e
date: 2026-12-31
batch: sheet-close-2
status: fixed
blast_radius: account
symptom: |
  Sheets a person reads or chooses from showed only a drag handle, no close control. Several also overflowed a small phone at large text, and the upgrade screen showed its way out only at the bottom of a long scroll.
concept: measurement_surface_hosts
sot_registry_entry: none
writers:
  - { file: lib/shared/widgets/sheet_top_bar.dart, method_or_widget: "SheetFrame.build", line: 120 }
readers:
  - { file: lib/features/home/widgets/day_detail_sheet.dart, method_or_widget: "DayDetailSheet.build", line: 70 }
hive_key_prefix: none
hive_key_formula: "none (screen layout only)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/sheet_close_ratchet_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "showDragHandle: true", absent: true }
proposed_fix: |
  One SheetFrame (the bar, then content that scrolls when it is too tall) on every read-or-choose sheet; a pinned bar inside the two draggable lists; every full-height opener uses useSafeArea; a test classes every sheet opener so a new one cannot ship without a way out.
regression_test_planned: |
  test/contracts/sheet_close_ratchet_test.dart, test/contracts/sheet_close_part2_test.dart
mutation_proof: |
  Eight breaks, one or more red tests each: a bar removed; a safe area dropped; an unclassed sheet added; busy dropped on the swap picker and on move meal; a tall sheet made non-scrolling; the day detail footer no longer held; the receipt card no longer giving way to its actions.
impact_analysis: |
  About forty sheets change their top edge. Closing gives the caller what a swipe down gave. The readiness check keeps no close button: closing it starts the workout. The workout card's DISMISS button is replaced by the bar.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "new and existing sheet tests, analyze" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no request changed" }
recurrence: "Same class as a41f7b (part 1); this is the rest of the founder's audit."
related_bugs: [a41f7b]
---

# c58d2e

The second half of the founder's "check every other pop-up form".
