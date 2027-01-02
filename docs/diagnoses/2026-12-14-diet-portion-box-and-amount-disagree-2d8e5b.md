---
bug_id: 2d8e5b
date: 2026-12-14
batch: number-field 3b (founder 2026-12-14, research on every number field; found by the field inventory)
status: fixed
tier: m_fix
blast_radius: platform
related_bugs: [3f8d1c, 9a4e2b]
recurrence: "Same class as the programme's finish-dialog and water finds: a typed number silently moved into a range (3f8d1c, 3e7b1d). A grep of docs/diagnoses for 'portion' / 'diet_plan_portion' (2026-12-14) finds the diet chart v3 B-pass seats (the serving over 4000 g, the no-calories item), not this. Not a recurrence of a portion bug."
symptom: |
  Diet chart > Search any food > portion sheet: `_onGrams` clamped the typed grams into `_m` (1..2000) but left the text, so `5000` in the box added 2000 g, `0` showed 0 and added 1 g, and an empty or unreadable box kept the old amount. Add read only `_m`. The macro line showed the clamped amount while the box showed another. Found by the number-field inventory (2026-12-14).
concept: diet_plan_free_pick
sot_registry_entry: diet_plan_free_pick
writers:
  - { file: lib/features/nutrition/widgets/diet_plan_portion_sheet.dart, method_or_widget: "_onGrams (was: clamp into _m, text kept)", line: 135 }
readers:
  - { file: lib/features/nutrition/widgets/diet_plan_portion_sheet.dart, method_or_widget: "build: freePickItem(multiple: _m) and Add (onPressed pops item)", line: 146 }
hive_key_prefix: not_applicable
hive_key_formula: "the item is returned to the diet chart screen, never stored by this sheet"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/nutrition_number_fields_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: no new write path."
forbidden_patterns_checked:
  - { pattern: "a clamp of the typed grams into _m", absent: true, scope: "lib/features/nutrition/widgets/diet_plan_portion_sheet.dart" }
proposed_fix: |
  `_m` follows the box only for a value inside 1..2000 g (`parseNumberInput`); outside it, or empty, the text stays as typed, Add is disabled (`hasCalories && inRange`), the `g` / `ml` suffix turns `AppColors.warn` (`suffixStyle`), and the name and macro line (which keep the last valid amount) are drawn at 0.45 opacity. Validity is judged on `_m` until the first edit (a `standard_serving_g` under 0.5 g opens with text `0` while `_m` is valid), and every stepper tap writes a valid value and clears the edit flag. The field is `WardNumberInput` 4.0 (`12.5` was accepted and clamped before; it is refused now, deliberately).
regression_test_planned: |
  test/contracts/nutrition_number_fields_test.dart group 'diet plan portion (2d8e5b)': 5000 disables Add, keeps the text, warns and dims, and a tap adds nothing; 0 and empty disable; 1 and 2000 are in range, 2001 is not; 1500 adds 1500 g; a 0.4 g serving opens with Add enabled; a stepper tap after an out-of-range edit is valid again; the macro line at 5000 still shows the last valid amount (300 g), not the clamped 2000 g.
mutation_proof: |
  Rule 21, git archive copy: `_m` clamped from any typed value SURVIVED the first run (Add was disabled anyway, so nothing observed the line); the test 'an out-of-range box keeps the last valid amount on the macro line' was added and it now reddens (1 failure), Add on `hasCalories` alone (red), validity ignoring the edit flag (red), opacity fixed at 1 (red).
impact_analysis: |
  Client only. The amount Add adds is the one the box shows. Not verified here: the sheet on a phone (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "lib/features/nutrition/widgets/diet_plan_portion_sheet.dart; test/contracts/nutrition_number_fields_test.dart and the sheet tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "The sheet stores nothing; the diet chart screen saves the plan as before." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1); no stored row is cleaned." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Diet plan portion: the box and the amount added disagreed

The typed grams were clamped into the amount but the text was kept, so `5000` added 2000 g. The amount now follows the box only within 1..2000 g; otherwise Add is disabled and the line dims.
