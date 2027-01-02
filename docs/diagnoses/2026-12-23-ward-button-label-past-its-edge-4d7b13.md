---
bug_id: 4d7b13
date: 2026-12-23
batch: as4b3-protein-meal (second code-review seat, finding 1)
status: fixed
blast_radius: account
related_bugs: []
recurrence: "Not a known one for this widget: the shared button was never measured with large text. The class is known from the water sheet of the same day (review of PR 617: a sheet that ran off a small screen)."
symptom: |
  Found by a code review that rendered it, never reported from a phone. With large system text on a narrow phone, the label of a WardButton is wider than the button and is cut at its edge. Measured with DM Sans (narrower than the app's button font) at twice the text size: PLAN MORE PROTEIN 284 px in a button of 254 px (320 dp) or 294 px (360 dp).
concept: ward_button_label
sot_registry_entry: not_applicable
writers:
  - { file: lib/shared/widgets/wardroom/ward_button.dart, method_or_widget: "WardButton.build: a Text without a width of its own in a Row", line: 107 }
readers:
  - { file: lib/features/profile/widgets/proposal_card.dart, method_or_widget: "ProposalCard._button, the longest label", line: 101 }
hive_key_prefix: not_applicable
hive_key_formula: "not applicable"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/wardroom/ward_button_label_fits_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: a widget without data."
forbidden_patterns_checked:
  - { pattern: "a clamp of the user's text size", absent: true, scope: "lib" }
proposed_fix: |
  The label stands in Flexible(FittedBox(scaleDown)): it keeps its size while it fits and shrinks to the button when it does not. No second line, so no button changes its height.
regression_test_planned: |
  The five labels of the suggestion cards at 320 dp and twice the text size, a label between two icons, a label that fits (size unchanged), and a button without a full width inside a Row.
mutation_proof: |
  The button before the fix: 6 of 8 red. SizedBox in place of Flexible: 6 of 8 red. BoxFit.contain in place of scaleDown: green, and the same thing here (a box without a minimum never enlarges its child).
impact_analysis: |
  45 files use the button. A label that fits is drawn as before (test). One that did not fit was cut and is now smaller. Nothing is stored or sent.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "ward_button.dart, one wrapper around the label." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No data." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No change." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No change." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# A button's label ran past its edge with large text

`WardButton` put its label into a Row with no limit, so a long label with large system text was wider than the button. It now shrinks to fit, on one line.
