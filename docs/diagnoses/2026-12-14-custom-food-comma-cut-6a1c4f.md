---
bug_id: 6a1c4f
date: 2026-12-14
batch: number-field 3b (founder 2026-12-14, research on every number field; found by the field inventory)
status: fixed
tier: m_fix
blast_radius: platform
related_bugs: [3f8d1c, 9a4e2b]
recurrence: "Same class as the number-field programme's earlier finds (3f8d1c a field that rewrote what was typed; 9a4e2b): a formatter that CUTS input silently changes the number. A grep of docs/diagnoses for 'FilteringTextInputFormatter' / 'cut to' / 'comma' (2026-12-14) finds 3f8d1c (the water target snapping) and no custom-food entry. Not a recurrence of a custom-food bug."
symptom: |
  My foods > custom food sheet: a value typed with a decimal COMMA (comma-locale keypads) lost its decimal. `FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,1}'))` keeps only the match at position 0, so `1,5` became `1` and `3.71` became `3.7`, with no sign to the user, on the Weight / Volume field and all five nutrition fields. A custom food was saved with the wrong number. Found by the number-field inventory (2026-12-14), not reported by a user.
concept: custom_food_mutations
sot_registry_entry: custom_food_mutations
writers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method_or_widget: "_buildNumberField (was a TextField with the cutting allow-regex, now WardNumberInput)", line: 965 }
readers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method_or_widget: "_save / parseCustomFoodNumber on the field text", line: 736 }
hive_key_prefix: "custom_food_"
hive_key_formula: "customBox custom_food_<ms> (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/custom_food_values_sheet_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: no new write path."
forbidden_patterns_checked:
  - { pattern: "a FilteringTextInputFormatter.allow on a custom food number field", absent: true, scope: "lib/features/nutrition/widgets/custom_food_sheet.dart" }
proposed_fix: |
  The six number fields are the shared `WardNumberInput` (`NumberInputFormatter`): a comma reads as a dot, and a second decimal is REFUSED (the field keeps its text) instead of cut. Limits: Weight 5.1 (the 1..10000 rule stays in `_servingAmount` and the Save validator, on purpose looser), the five values 6.1 (a 10000 g serving of a 2000 kcal / 100 g food is 200000; the 1-decimal design is kept). `enabled: !_locked` is forwarded (the shared field gained `enabled`), so an approved food stays read-only (rule 4c). Programmatic writes (`_onWeightChanged`) are never judged by the formatter.
regression_test_planned: |
  test/widgets/custom_food_values_sheet_test.dart: `1,5` typed into Fat of a 30 g food reads `1.5` and saves 5 per 100 g (the cut saved 3.33); `3.71` over `3.7` is refused (the text stays `3.7`). Every custom food sheet test (lock, edit, estimate, unit, values) green unchanged.
mutation_proof: |
  Rule 21, git archive copy, replacement count asserted: the value fields' decimals 1 -> 2 reddens the values test (3.71 accepted). 1 -> 0 SURVIVED and is equivalent here: the shared formatter is never stricter than the value already in the field, and every value in that test already holds one decimal; the comma reading itself is the shared formatter's own (3a tests).
impact_analysis: |
  Client only. A typed custom food value is saved as typed. Not verified here: a comma-locale keypad on a phone (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "lib/features/nutrition/widgets/custom_food_sheet.dart; test/contracts/nutrition_number_fields_test.dart and the sheet tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "customBox row shape unchanged; the values test reads the stored per-100 value back from Hive." }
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

# Custom food: a value typed with a comma lost its decimal

The number fields used an allow-regex that kept only its first match, so `1,5` saved as 1. They are now the shared field: a comma is a dot and a second decimal is refused, never cut.
