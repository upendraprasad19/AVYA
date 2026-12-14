---
bug_id: b76754
date: 2026-12-13
batch: oi348-walk-2026-12-13 (CI red on PR 509)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: []
recurrence: "Same class as the clock-dependent tests in memory feedback_clock_dependent_tests_class (a test reads the wall clock through code under test). Not the same file as an earlier instance."
symptom: |
  CI "Unit Tests shard 1/4" failed on PR 509 twice (03:12 and 03:25 UTC, 08:42 and 08:55 IST) with test/widgets/unknown_caption_wrap_test.dart "AiBreakdownCard: the caption is a full-width line under the row and wraps" at text scale 1.3: "A RenderFlex overflowed by 22 pixels on the right". The same code passed on main at 19:34 UTC and passed locally in the afternoon.
concept: ai_breakdown_card_meal_slot_chip_row
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: "MealTypeNotifier.build returns inferMealSlot(DateTime.now())", line: 1441 }
readers:
  - { file: lib/features/nutrition/widgets/ai_breakdown_card.dart, method_or_widget: "AiBreakdownCard watches mealTypeProvider and draws the LOGGING TO chip row", line: 60 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/unknown_caption_wrap_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: test only."
forbidden_patterns_checked:
  - { pattern: "inferMealSlot", absent: true, scope: "test/widgets/unknown_caption_wrap_test.dart" }
proposed_fix: |
  The test pins the meal slot to lunch with a MealTypeNotifier subclass override, so the card no longer depends on the hour. No product code changed. The real "LOGGING TO" rows are a plain Row in three places (ai_breakdown_card.dart, scan_meal_section.dart, log_food_modes/search_mode_body.dart); whether the 9-letter BREAKFAST label overflows them in the real font at the largest accessibility text size is unmeasured and filed as its own OI.
regression_test_planned: |
  test/widgets/unknown_caption_wrap_test.dart itself: both text scales now run with the slot pinned, so the result is the same at every hour.
mutation_proof: |
  Rule 21. Probe first: a scratch test rendered the card at scale 1.3 for each slot (override of mealTypeProvider): breakfast overflowed by 22 px, lunch, dinner and snack passed. Then the pin in the test was changed from lunch to breakfast (grep count of the mutant 1, of the original 0): 1 test red, the same 22 px overflow (3 passed). The pin was restored (grep count of lunch 1) and all 4 tests pass. The clock itself cannot be faked here (no libfaketime), so the mutant stands in for "the clock says breakfast".
impact_analysis: |
  One test file. No stored value, provider, sync or server path changes. Until it merged every CI run between 05:00 and 10:30 IST on main or a PR failed shard 1.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "test/widgets/unknown_caption_wrap_test.dart; four tests green; probe over four slots." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No read or write changed." }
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

# Caption wrap test: the card's meal slot came from the clock

The test never fixed the card's meal slot. `MealTypeNotifier.build` infers it from the wall clock, and only the morning slot's 9-letter label (`BREAKFAST`) made the "LOGGING TO" row 22 px too wide in the Ahem test font at text scale 1.3. CI therefore failed from 05:00 to 10:30 IST and passed the rest of the day. The test now pins the slot.
