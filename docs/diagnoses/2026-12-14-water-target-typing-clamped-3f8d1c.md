---
bug_id: 3f8d1c
date: 2026-12-14
batch: number-field 3a-0 (founder 2026-12-14, research on every number field; this bug was found in the field inventory)
status: fixed
tier: m_fix
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence. grep 'water target' / 'water_quick_sheet' / 'clamp' over docs/diagnoses and the memory index (2026-12-14): the water target has diagnoses for its computation and sync, none for typing into the edit sheet. The class (a formatter or onChanged that rewrites a value into a range on every keystroke) has no earlier diagnose."
symptom: |
  Home > water quick sheet > EDIT TARGET: typing a target is impossible. The first digit is rewritten at once: any single digit is below the floor, so "3" or "9" shows "2500", with the caret at the end; the next digit makes "25003", which the four-digit limit cuts back to "2500". The field can never leave 2500 by typing. Only the +/- steppers could change the target. Found by reading the code during the number-field inventory (founder report 2026-12-14), not reported by a user.
concept: water_target
sot_registry_entry: water_target
writers:
  - { file: lib/features/home/widgets/water_quick_sheet.dart, method_or_widget: "_EditWaterTargetSheetState._onTextChanged (before: clamped every keystroke into floorMl..ceilingMl and rewrote the controller text)", line: 356 }
  - { file: lib/features/home/widgets/water_quick_sheet.dart, method_or_widget: "SAVE TARGET pops (reset false, newMl: _typedMl) only while canSave", line: 487 }
  - { file: lib/core/services/water_target_service.dart, method_or_widget: "WaterTargetService.setUserOverride (unchanged; still clamps)", line: 76 }
readers:
  - { file: lib/features/home/widgets/water_quick_sheet.dart, method_or_widget: "_openEditTarget awaits the sheet and calls setUserOverride(result.newMl)", line: 55 }
  - { file: lib/core/services/water_target_service.dart, method_or_widget: "currentTargetMl (the override first)", line: 32 }
hive_key_prefix: water_target_override_ml
hive_key_formula: "userBox['water_target_override_ml'] (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/water_target_typing_test.dart
ist_handling: []
provider_invalidations: [waterTargetProvider]
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the override is written to the open user's userBox by the existing service."
forbidden_patterns_checked:
  - { pattern: "a bare 3000 literal in water_quick_sheet.dart (water_target_writer_to_reader_test greps for one)", absent: true, scope: "lib/features/home/widgets/water_quick_sheet.dart" }
  - { pattern: "controller text rewritten inside _onTextChanged", absent: true, scope: "lib/features/home/widgets/water_quick_sheet.dart" }
proposed_fix: |
  Typing is never rewritten. The field is the shared WardNumberInput (lib/shared/widgets/wardroom/ward_number_input.dart; 4 digits, no decimals, Done) with the shared rules (lib/core/utils/number_input.dart). _selectedMl follows the typed value only while it is inside 2500..4000. Out of range or empty: SAVE TARGET is disabled (WardButton's disabled style) and the existing "2.5 – 4.0 L range" line turns the warn colour when the field holds an out-of-range number; nothing else moves, so the sheet keeps its height. The steppers start from the typed value brought into the range (_stepBase), so "-" after "9999" gives 3900 and "+" is disabled there. SAVE pops the typed value; WaterTargetService.setUserOverride still clamps (unchanged writer). Founder decision 2026-12-14 ("go with your recommendations": one shared number field everywhere, the water bug fixed with it).
regression_test_planned: |
  test/contracts/water_target_typing_test.dart, BEHAVIOURAL through the public door (Home's WaterQuickSheet, EDIT TARGET) on real Hive: "3", "30", "300", "3000" show exactly as typed and SAVE stores 3000 (read back through currentTargetMl); "300" shows as typed with SAVE disabled and the range line in the warn colour; "9999" shows as typed, SAVE and + disabled, "-" gives 3900 which SAVE stores; an empty field disables SAVE. The shared rules: test/core/number_input_test.dart; the field: test/widgets/wardroom/ward_number_input_test.dart.
mutation_proof: |
  Rule 21, ten mutants across the three new or changed files, each applied by an exact-match replace asserted to hit once and run against the three test files; none counted on a compile error. Water sheet: the old per-keystroke clamp and rewrite restored (4 red); the steppers back on the stale _selectedMl (1 red); SAVE always enabled (3 red). Shared rules: comma conversion removed (3 red); old-value limits removed (2 red); the parser's digit-shape guard removed (1 red). Field: select on every tap (3 red, after the tap test was fixed to space its taps past the double-tap window; the first run reddened only 1 because two quick taps were a double tap); no autofocus select (1 red); the SDK selectAllOnFocus off (2 red); the pointer-down record removed (3 red).
impact_analysis: |
  Client only. The stored override and its service are unchanged; only how the sheet turns typing into a value. Behaviour changes: typing works; an out-of-range or empty field can no longer be saved (before, the clamp made every value savable); the field selects its text on the tap that focuses it. Not verified here: the keypad on a real phone and on iPhone Safari (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "water_quick_sheet.dart, number_input.dart, ward_number_input.dart; 24 tests green in three files; ten mutants red." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The SAVE tests read the stored override back through WaterTargetService.currentTargetMl on a real Hive box (3000, 3900)." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "The override is device-local (water_target_service.dart:69 doc)." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Water target: typing was rewritten on every keystroke

The edit-target sheet clamped each keystroke into 2500–4000 ml and wrote the
clamped number back into the field, so the first digit became "2500" and no
target could be typed. The field now keeps what is typed; SAVE is disabled
while the number is outside the range or the field is empty, and the range
line warns.
