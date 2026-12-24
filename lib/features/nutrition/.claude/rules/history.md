---
paths:
  - "providers/meals_by_day_provider.dart"
  - "providers/nutrition_history_provider.dart"
  - "providers/nutrition_provider.dart"
  - "repositories/nutrition_repository.dart"
  - "screens/nutrition_history_screen.dart"
  - "screens/nutrition_screen.dart"
  - "services/nutrition_history.dart"
  - "services/nutrition_history_views.dart"
  - "services/past_meals.dart"
  - "services/protein_meal.dart"
  - "services/usual_foods_for_plan.dart"
  - "widgets/history/**"
  - "widgets/insights_section.dart"
  - "widgets/meal_day_picker_sheet.dart"
  - "widgets/weekly_chart_card.dart"
---

# Nutrition history and the weekly chart

## What lives here

- `nutrition_history_screen.dart` — Nutrition History (`/nutrition/history`): since-day-one trend chart, consistency heatmap, hit-rates, macro split, calories vs weight, patterns, top foods, insight lines, day sheet. See the `nutrition_history` row.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `nutrition_history` + `nutrition_target_history` (2026-11-25, `docs/plans/nutrition-history.md`) | History is DERIVED (nothing stored): `services/nutrition_history.dart` (pure) builds one `NutritionDay` per IST day from the first day (the earlier of the onboarding day and the first meal) with the SAME row predicate as `totalMacrosForDate`. Target history is STORED at `userBox['target_history']` by `TargetHistoryService` (`lib/core/services/target_history_service.dart`: `reconcile` records, `adoptFromCloud` merges the cloud backup; see `lib/core/services/CLAUDE.md`). | `nutritionHistoryProvider` (`providers/nutrition_history_provider.dart`, own `<anon>` guard) -> `screens/nutrition_history_screen.dart` (route `/nutrition/history`, opened by the always-visible SEE FULL HISTORY row of `widgets/insights_section.dart`; free for everyone; no network, no AI call) + `widgets/history/*`. **Day classes:** not logged / in progress (today) / partial (under 25 % of the day's calorie target, 300 kcal with no target) / complete. ONLY complete days enter averages, hit-rates, runs, weekly buckets, patterns and insight lines; top foods, days logged and the day sheet use every logged row. On target = calories within 10 % AND protein at 90 % or more (founder rule). Calories in the band with protein short is `lowProtein` ("Low protein"), never "under". A `date` that is not a strict day key (`parseDayKey`: ten characters, a real date) is counted nowhere; the series never starts more than `kHistoryMaxDays` (ten years) back; a calorie target of 0 judges nothing. A day before the first recorded target is judged against that first one (`assumed`) and the screen says so. Water is judged against each day's OWN target (`JudgedDay.waterTargetMl`: today's weight and job, that day's place in the plan; no history of the target is stored). With no target entry at all the target line, hit-rates and target insights hide and statuses stay neutral. All calendar maths on date KEYS (`parseDayKey`, defined in `lib/core/utils/day_key.dart` since OI-538 4e-ii-a2-i and re-exported by `nutrition_history.dart`), never a device-local `DateTime`. The monthly weight change (`weightFor`) is `weightChangeOver` in `lib/core/utils/weight_change.dart` (`weighIns` / `weightChangeText` moved there, re-exported by `nutrition_history_views.dart`), the ONE rule the coach and the weekly report port (SoT `weight_change_rule`). New history aggregates are NOT the coach's `getDailyMacros` / `getWeeklyAverages` (those count every logged day over a fixed window and feed the AI prompt). **v2 (2026-11-26, `docs/plans/nutrition-history-v2.md`):** the header uses ALL days (days logged, of the last 30 days incl. today, average protein on full days, the logging run); hit-rate RUNS for calories and protein SKIP a day that is not a full day (only a full day that misses breaks; a run is not current when its last full day is over 7 days old; water keeps the break rule, diagnose `60dc46`); the calendar is one block per month (`monthBlocks` is the one layout for painter and tap), low protein red; top foods fold food FAMILIES (`kFoodFamilies`, ordered, whole-token, diagnose `3cfcc6`); new views in `services/nutrition_history_views.dart` + `widgets/history/history_more.dart`. **Learned facts (AS1b4, OI-712, `docs/plans/athlete-state-as1b4.md`; read by the Captain's Log, AS2b1):** `mealRowSlot` is the ONE read of `meal_type` in `nutrition_history.dart` (a row with no meal type is in no slot); `NutritionDay.mealSlots` are the slots with a meal row, NOT the keys of `caloriesBySlot`; `isGoodLoggingDay` (2 or more slots), `loggingConsistency` and `meetsLoggingAsk` (3 a week); `topFoods(slot:)` with `TopFoods.favourites` (3 or more distinct days) and `favouriteFoodsConfidence`; `proteinShortFact`, of which `slotProteinLine` is the sentence (the History over every day, the Captain's Log and the N3 card over `recentDays`). Rules and bars: `docs/architecture/athlete-state.md`. Tests `test/contracts/nutrition_history_writer_to_reader_test.dart`, `nutrition_target_history_writer_to_reader_test.dart`, `test/features/nutrition/nutrition_history_screen_test.dart`. | + `test/features/nutrition/nutrition_history_v2_test.dart`, `test/features/nutrition/logging_facts_test.dart`, `test/contracts/nutrition_history_as1b4_characterisation_test.dart`. |
| `weekly_nutrition_provider_invalidation` (bug bae4dd, 2026-09-28) | `nutrition_provider.dart` `logFood` (already-correct, invalidates on every meal log) + `day_rollover_service.dart` `_doRolloverWithRef` (was MISSING entirely — added 2026-09-28) | `nutrition_screen.dart`'s weekly chart/avg (`ref.watch(weeklyNutritionProvider)`). See `docs/diagnoses/2026-09-28-weekly-nutrition-provider-invalidation-bae4dd.md`. **2026-11-25:** the provider is also in `profileDerivedSurfaceProviders` (a target change refreshes the cards, diagnose `a9d5c3`), its bar index is `weekIndexOfDateKey(dateStr, istToday)` on date keys (diagnose `d7b3f1`: a Monday taken from `now` kept the time of day and put every later day one bar early), and its targets come from the shared resolver. Tests `weekly_nutrition_day_bucket_behavioral_test.dart`, `weekly_nutrition_follows_target_change_behavioral_test.dart`. |

## Tests pinning the rules here

- `test/contracts/nutrition_history_writer_to_reader_test.dart`, `test/contracts/nutrition_target_history_writer_to_reader_test.dart`, `test/contracts/nutrition_targets_resolver_preservation_test.dart`, `test/contracts/weekly_nutrition_day_bucket_behavioral_test.dart`, `test/contracts/weekly_nutrition_follows_target_change_behavioral_test.dart`, `test/features/nutrition/nutrition_history_screen_test.dart` (Nutrition History, 2026-11-25)
- `test/contracts/day_rollover_provider_invalidation_behavioral_test.dart` (Test E pins `weeklyNutritionProvider` invalidation on rollover — canonical `behavioral_test_path` for `weekly_nutrition_provider_invalidation`)
