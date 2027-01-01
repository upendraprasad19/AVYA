---
bug_id: a3e17f
date: 2026-12-31
batch: web-check-fixes
status: fixed
blast_radius: account
symptom: |
  A day with 340 kcal logged at two meals counted as a full food day in the daily burn, and pulled the user's own number down.
concept: low_food_day_answers
sot_registry_entry: low_food_day_answers
writers:
  - { file: lib/features/profile/providers/low_food_days_provider.dart, method_or_widget: "LowFoodDaysNotifier.answer", line: 36 }
  - { file: lib/features/profile/services/daily_burn.dart, method_or_widget: "_foodDays", line: 238 }
readers:
  - { file: lib/features/profile/providers/daily_burn_provider.dart, method_or_widget: "dailyBurnProvider", line: 48 }
  - { file: lib/features/profile/widgets/captains_log/low_food_day_card.dart, method_or_widget: "LowFoodDayCard", line: 15 }
hive_key_prefix: low_food_day_answers
hive_key_formula: "userBox['low_food_day_answers'] -> {'YYYY-MM-DD': {kcal, all}}"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/low_food_days_writer_to_reader_test.dart
ist_handling: ["the day keys of the food history, IST; today from the history's own todayKey"]
provider_invalidations: ["none by hand: dailyBurnProvider watches lowFoodDaysProvider"]
telemetry_op_types:
  success: []
  failure: [low_food_day_answer]
cross_account_guard: "the answer is written only while the Hive owner is the one the notifier was built for"
forbidden_patterns_checked:
  - { pattern: "the stored bmr as the resting burn", absent: true }
proposed_fix: |
  A food day under half of the resting burn counts only after the user says "That was all". Over one unanswered low day in ten a window gives no number. Who eats very little is not asked and sees no number.
regression_test_planned: |
  test/contracts/low_food_days_writer_to_reader_test.dart
mutation_proof: |
  Six breaks, each applied and red: suggestions for who eats very little (1, calorie_card_behavioral_test), the one-in-ten limit off (3 tests), an answer kept for other calories (2), the very-low-intake rule off (1), a confirmed day widens the range (1), the owner check off (1).
impact_analysis: |
  Captain's Log, the coach's copy of it and the calorie suggestions read the same reading. isGoodLoggingDay keeps its meaning for the food log entry and the Progress Review.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "targeted tests and analyze green" }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "one new key, written and read on a real box in the test" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "local only, nothing sent" }
recurrence: "Not a recurrence: the as4a1 plan left low days in on purpose and only widened the range; the founder asked for more on 2026-12-30."
related_bugs: []
---

# a3e17f - A half-logged food day counted as a full one

A floor alone would harm who fasts: with one fast day a week left out, the shown range was right for 42 % of simulated
users, against 84 % with the days in. So the app asks, and stays silent while too much is unanswered.

Code review: an answer about the first days of a window that ended on Monday was dropped by the clean-up in the same write, so it was asked again. The clean-up now goes by `oldestBurnDay` (tested for each weekday).
