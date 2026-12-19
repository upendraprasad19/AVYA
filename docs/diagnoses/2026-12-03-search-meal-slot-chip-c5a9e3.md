---
bug_id: c5a9e3
date: 2026-12-03
batch: search-meal-picker (programme step 5a, OI-558 item 5)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [1261a4]
recurrence: "Not a recurrence of 1261a4 (the Search tab used its own time-of-day inference; fixed by reading mealTypeProvider). This is the missing control: the tab reads the one provider correctly but shows no way to see or change the slot. The new chip writes through the same provider, so the one-source rule of 1261a4 is kept."
symptom: |
  On the Log Food sheet's SEARCH tab, tapping a food in the All or Recent list logged it at once to whatever slot the sheet held (the tapped slot's own + LOG, or the time of day), with no visible slot and no way to change it. The AI, scan and barcode tabs show a LOGGING TO chip; Search did not. Logging yesterday's dinner at noon from Search was impossible.
concept: meal_slot_inference_drift
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method_or_widget: "the LOGGING TO MealSlotChip: onSelected writes mealTypeProvider.notifier.select(s)", line: 73 }
readers:
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method_or_widget: "_SearchResultsList and _RecentLogs onTap: ref.read(mealTypeProvider) at the tap (unchanged; the Recent list reads it at line 307)", line: 242 }
  - { file: lib/features/nutrition/widgets/log_food_sheet.dart, method_or_widget: "_buildHeader: the LOG TO title watches the same provider", line: 121 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged: computeLogKey(date, meal_type, items), first free occurrence"
sync_methods: []
restore_methods: []
cloud_table: nutrition_logs
cloud_columns: []
contract_test_path: test/widgets/log_food_sheet_search_respects_locked_slot_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: the chip only moves the in-memory mealTypeProvider; the write path and its owner guard are untouched."
forbidden_patterns_checked:
  - { pattern: "a local time-of-day slot inference in search_mode_body.dart", absent: true }
proposed_fix: |
  A LOGGING TO chip (the existing MealSlotChip, the same one the AI card and the scan editor use) under the filter row of SearchModeBody, shown for All and Recent and hidden for Saved Meals (which asks for its own slot). It shows ref.watch(mealTypeProvider) and writes ref.read(mealTypeProvider.notifier).select(s), so the sheet's LOG TO title, the other tabs and the next tap all follow it. No writer changed.
regression_test_planned: |
  test/widgets/log_food_sheet_search_respects_locked_slot_test.dart, new third testWidgets: the chip shows on All and Recent and not on Saved Meals; after picking a slot that disagrees with the clock the chip shows it, the provider holds it and the tapped result's nlog_ row carries it.
mutation_proof: |
  Rule 21, each mutant applied once with the match count 1, the lib file restored byte-identical: chip never shown, chip also on Saved Meals, chip only on All, selection ignored, chip showing a fixed slot. 5 of 5 red in the new test (the first four through the visibility and provider assertions, the fixed-slot one through the label check).
impact_analysis: |
  One widget, display plus a write to an existing in-memory provider. The sheet's other tabs are unchanged; a tab that picks a slot already moves the same provider for the whole sheet, so a pick on Search is seen by AI, Scan and Barcode too (the same as picking there). Moving an already logged row is step 5b.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "search_mode_body.dart; the three Search slot tests green; analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The tap writes one nlog_ row through logFood as before; the new test reads it back and checks meal_type." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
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

# Search tab shows no meal slot and cannot change it (OI-558 item 5)

Writer and reader by file:line are in the front matter. The slot has one source, `mealTypeProvider`
(diagnose `1261a4`); this change adds a way to see and set it on the one tab that lacked it.

Device check (added to the programme's end list): open Log Food, SEARCH, All: the LOGGING TO chip
shows the slot; change it, log a food, and the food lands in the chosen slot of today's meals.
