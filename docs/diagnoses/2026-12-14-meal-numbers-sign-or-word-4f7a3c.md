---
bug_id: 4f7a3c
date: 2026-12-14
batch: number-field 3b (founder 2026-12-14, research on every number field; found by the field inventory)
status: fixed
tier: m_fix
blast_radius: platform
related_bugs: [3f8d1c, 9a4e2b]
recurrence: "Not a recurrence of a logged-unknown bug (a grep of docs/diagnoses for 'Infinity' / 'double.tryParse' / 'edit_macros' on 2026-12-14 finds the 6d-i marker work, not this). The parse class is the programme's: `parseNumberInput` (3a) refuses signs, exponents and NaN / Infinity, which `double.tryParse` accepts."
symptom: |
  Nutrition > Edit Macros and the scan result editor had no input formatter and parsed with `double.tryParse`, which accepts `-5`, `1e9` and `Infinity` (a web keyboard types letters into a number field). `-5` logged a negative macro; `Infinity` reached `.round()` (`updateFoodLog`, the scan editor's `toMap`), which throws `Unsupported operation: Infinity or NaN toInt`. Found by the number-field inventory (2026-12-14).
concept: nutrition_logged_unknown
sot_registry_entry: nutrition_logged_unknown
writers:
  - { file: lib/features/nutrition/widgets/edit_macros_sheet.dart, method_or_widget: "editMacrosSavePlan (five double.tryParse, now parseNumberInput)", line: 64 }
  - { file: lib/features/nutrition/widgets/scan_meal_section.dart, method_or_widget: "_EditableItem getters kcalRaw / protein / carbs / fat / fiber", line: 831 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: "updateFoodLog rounds every total", line: 1207 }
  - { file: lib/features/nutrition/widgets/scan_meal_section.dart, method_or_widget: "_EditableItem.toMap rounds", line: 845 }
  - { file: lib/core/services/logged_unknown_rules.dart, method_or_widget: "typedFields (double.tryParse, now parseNumberInput)", line: 98 }
hive_key_prefix: "nlog_"
hive_key_formula: "nlog_<IST date>_<slot>_<8 hex> (unchanged)"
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
  - { pattern: "double.tryParse on an Edit Macros or scan editor field", absent: true, scope: "lib/features/nutrition/widgets/edit_macros_sheet.dart lib/features/nutrition/widgets/scan_meal_section.dart lib/core/services/logged_unknown_rules.dart" }
proposed_fix: |
  Both sheets use the shared `WardNumberInput`: Edit Macros whole numbers (kcal 5.0, protein / carbs / fat 4.0, fiber 3.0; the prefill is an int, so a decimal is refused now, deliberately), the scan editor kcal 5.1 and grams 4.1 (the AI can give 12.5; values are rounded at save as before). A sign, an exponent or a word is refused while typing. The parsers that feed the save move to `parseNumberInput` (a null keeps today's `?? 0` / not typed): `editMacrosSavePlan`, `typedFields` (`lib/core/services/logged_unknown_rules.dart`, platform tier) and the scan getters. Effect: a comma-typed `7,5` in the scan editor now reads 7.5 instead of 0, so the Atwater fallback fires only for a truly blank kcal. A refused edit leaves the text equal to its prefill, which `typedFields` skips, so it never counts as a statement. The AI breakdown card (already digits-only) moves to the same field and parse. B-pass folds: an Edit Macros field whose text still equals its prefill sends the prefill's own value (`double.tryParse`, as before), so a legacy stored negative total is not zeroed by a save that did not touch it; the AI card's Save and `statedByWholeNumber` share one parse, `wholeNumberOf` (`parseNumberInput` rounded), so a statement is exactly a field Save stores a typed number for (`3.5` is a statement and stores 4).
regression_test_planned: |
  test/contracts/nutrition_number_fields_test.dart groups 'edit macros never takes a sign or a word' (the save plan reads -5, 1e9, Infinity and NaN as 0 and finite; typedFields ignores them; a sign typed over a blank unknown field keeps the marker and leaves the field out) and 'scan editor never takes a sign or a word' (through the real ScanMealSection: -5, 1e9 and Infinity refused, 212,5 reads 212.5). test/widgets/saved_food_unknown_card_test.dart rewritten for refuse-not-cut.
mutation_proof: |
  Rule 21, git archive copy: `double.tryParse` back in `editMacrosSavePlan` (red) and in `typedFields` (red); the scan kcal field at 0 decimals (red); the AI card fiber not last (red).
impact_analysis: |
  Client only. No negative or non-finite macro can be saved from these sheets. Not verified here: a hardware keyboard on the web (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "lib/features/nutrition/widgets/edit_macros_sheet.dart; test/contracts/nutrition_number_fields_test.dart and the sheet tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The nlog row shape is unchanged; logged_unknown_behavioral_test and logged_unknown_rules_test green." }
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

# Edit Macros and the scan editor accepted a sign or a word

No formatter and `double.tryParse` let `-5` and `Infinity` through; `Infinity` crashed the save. Both sheets are the shared field now, and their parsers use `parseNumberInput`.
