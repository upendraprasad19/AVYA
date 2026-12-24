---
scope: nutrition
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-24
status: active
---

# Nutrition — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/features/nutrition/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/features/nutrition/` owns the 🥗 Nutrition tab + Diet Plan flow.

Screens / sections:

- `nutrition_screen.dart` — top targets + today's macros + Log Food sheet (five modes: AI, scan, cart, barcode, search) + saved meals + water + today's meals card (from saved diet plan). Each meal-slot's "LOG TO {SLOT}" tap opens `log_food_sheet.dart` with `lockedSlot` set; the free-floating "LOG FOOD" button (left half of `LogActionRow`) opens it unlocked. **LOG HYDRATION** (right half, 2026-11-01) opens `showHydrationSheet` (`hydration_sheet.dart`), a bottom sheet that hosts the unchanged `HydrationCard` (water glasses, +250/+500 ml, urine status) — the card is no longer inline on the page, so the logged meals sit directly under the two buttons. Pinned by `test/contracts/nutrition_screen_layout_test.dart` + `test/widgets/log_action_row_and_hydration_sheet_test.dart`.

Service layer: `lib/core/services/nutrition_write_service.dart` (single writer
for `nlog_*` Hive rows + `nutrition_logs` cloud) + `nutrition_read_service.dart`.

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/diet-plan.md` | `diet_plan_saved_loaded`; `diet_plan_target_stamp` (goal-change-targets B4, 2026-11-18); `diet_plan_totals_and_fit` + `diet_plan_free_pick` (diet chart v3, 2026-11-17, OI-517 is the Portions / Grams follow-on); "Diet-plan meals not visible on nutrition screen"; "Diet plan over-delivers protein 2-3× target"; "Generated plan composes absurd meals (Pringles at dinner, double rice at breakfast, zero vegetables, Greek Yogurt twice/day)"; "Diet plan offers processed / imported / branded foods, soy at every meal, two grains in a meal (Thums Up in an Evening Snack, 2026-11-14)"; `diet_plan_screen.dart` |
| `.claude/rules/diet-strategy.md` | `diet_preference_vocabulary` (food type, Unit 2a, diagnose `6f5aaa`); `diet_strategy_targets` (diet strategy, Unit 3a; ON since Unit 3b-3, `kDietStrategyDefaultOn = true`, local kill switch `configBox['disable_diet_strategy']` until OI-511); `diet_supplements` (diet plan Unit 4a; default ON with a per-user opt-in that is off for everyone, local kill switch `configBox['disable_diet_supplements']` until OI-512) |
| `.claude/rules/portions.md` | `diet_serving_view` (OI-517, 2026-11-18) |
| `.claude/rules/custom-foods.md` | `food_search_own_foods` (OI-557 + OI-212, 2026-12-03, diagnose `a59977`); `custom_food_edit` (programme step 4a, OI-558 item 1, 2026-12-03, diagnose `d3b7e1`, bug class 2.185); `custom_food_delete` (programme step 4b, OI-577, 2026-12-03, diagnose `b3c7d4`); `custom_food_values` (programme step 6a, OI-558 item 2, 2026-12-03, bug class 2.188); `custom_food_unit` (programme step 6b, OI-558 item 3, 2026-12-04, bug class 2.189); `custom_food_estimate` (programme step 6c, OI-558 item 4, 2026-12-04, diagnose `8c4f2e`); `nutrition_logged_unknown` (programme step 6d-i, OI-587, 2026-12-05, bug class 2.190); `saved_food_resolution` (programme step 7, OI-558 item 4, 2026-12-05, diagnose `e7b3d2`, bug class 2.191) |
| `.claude/rules/ai-logging.md` | `food_text_analysis` daily cap; `gateway_retry_cap` (OI-428, diagnose `5b1e0a`); `ai_breakdown_notifier_save_meal` telemetry (APK +43 obs 1, diagnose `d8e2f4`, 2026-09-16); "Scan meal result not editable"; "Counters increment on save not API call"; `food_logger_section.dart`; `scan_meal_section.dart`; `cart_auditor_section.dart` |
| `.claude/rules/meals.md` | `food_log_delete_with_undo`; `saved_meals`; `logged_item_amount_text` (2026-12-24); `meals_by_day` + `meal_relog` (2026-12-24); `nutrition_log_retag` (obs 1, 2026-09-20); `nutrition_item_move` (step 5b, OI-558 item 6); "A double tap logs a meal twice (OI-493 Landing B)"; "Meal-slot time-of-day inference drifts across call sites"; "A split must ALLOCATE the stored totals, never recompute them from the items"; `log_food_sheet.dart` |
| `.claude/rules/water.md` | `water_logs`; `water_target`; `hydration_card.dart` |
| `.claude/rules/history.md` | `nutrition_history` + `nutrition_target_history` (2026-11-25); `weekly_nutrition_provider_invalidation` (bug bae4dd, 2026-09-28); `nutrition_history_screen.dart` |

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `nutrition_total_calories` | `nutrition_write_service.dart` `logMeal` | `nutrition_read_service.dart` + home `NutritionRing` (through `nutritionSummaryProvider`) + nutrition screen. **Hive key:** `nlog_<IST date>_<slot>_<8 hex>` from `computeLogKey` (v5 over the sorted item names and grams; was `String.hashCode`, H-17) (`hive_field_name_nlog` SoT), plus an occurrence suffix `_2`, `_3`, ... when the same meal is logged again the same day in the same slot (OI-493 Landing B, founder decision F4: the same meal twice is TWO entries). `logMeal`, `moveMealLog`, both UNDO paths and `NlogKeyMigrator` write the first FREE occurrence (`firstFreeLogKey`, chosen and put with no `await` between); the one key shape is `NutritionWriteService.kNlogKeyShape` (never strip a bare `_\d+$`: an 8-hex hash can be all digits). An `overrideTotalCals` / `overrideTotalProtein` applies only when > 0 (a 0 AI total falls back to the items' sum). Test `test/contracts/nlog_repeat_adds_entry_behavioral_test.dart`. Names live in `items[]`: there is NO top-level `food_name` (read it with `NutritionReadService.deriveMealDisplayName` / `shortMealDisplayName`; guard `nlog_food_name_reader_guard_test.dart`, OI-493). |
| Today's meals slot and the fiber target, as the coach repeats them (OI-538 Landing 3b, c7d4e2) | none: rules over `nlog_*` rows and the profile | `DailyNutritionNotifier`'s meal groups and `TodaysMealsCard` group each meal through `mealCardSlotOf` (`lib/core/utils/meal_card_slot.dart`: the stored `meal_type` alone, any case; anything but breakfast / lunch / dinner is a snack, so a meal with no type still shows; no writer stores a `meal_type_label`, the provider adds one for display); `DailyNutritionNotifier` and the Diet chart (generation and PDF) read the fiber target through `fiberTargetOf` (`nutrition_targets_resolver.dart`: a number `fiber_grams`, else 30; nothing writes `fiber_grams` today, so every profile reads 30). The coach snapshot's `meals_today` and `today_nutrition.fiber_target_g` call the same two functions, and its totals are `totalMacrosForDate` rounded once. Test `test/contracts/coach_snapshot_numbers_behavioral_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Missing projection on MY TARGETS | Both `_buildNutritionTargetsInner` (profile `nutrition_targets.dart`) and `nutrition_screen._projectionLine` must read `current_weight_kg`, `target_weight_kg`, and `pace_preference` from the user profile. Projection only shown for `lose_fat`/`build_muscle` goals with non-zero gap. With `enable_one_forecast` ON (AS1b3, OI-711, dark, default OFF) both lines print `goalForecastProvider`'s one sentence instead (`lib/features/profile/CLAUDE.md`). | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| A sentence with a tappable piece typed as a `Row` of `Text`s runs off a narrow phone (the empty YOUR FOODS line was 310 px in DM Sans against 276 px on a 320 dp phone; the same `Row` was typed twice more on Train) | A `Row` cannot wrap. The empty hint and the header of an "own items" section are the shared `OwnItemsEmptyHint` / `OwnItemsHeader` (`lib/shared/widgets/own_items_section.dart`): a label gives way with an ellipsis, a sentence wraps, an action never shrinks. A new own-items strip calls both; never a `WidgetSpan` for the tappable words (the framework scales it by the text size and a `Text` inside scales again). Tests: `test/contracts/your_foods_empty_line_no_overflow_test.dart`, `test/widgets/own_items_section_test.dart`, `test/contracts/own_items_section_wiring_test.dart` | OI-714, diagnose `4d9a2f` |

## Tests pinning the rules here

- `test/contracts/nutrition_total_calories_writer_to_reader_test.dart`
- `test/contracts/food_log_notifier_to_nutrition_log_items_test.dart`
- `test/contracts/food_log_id_and_name_test.dart`
- `test/contracts/food_library_v4_upgrade_behavioral_test.dart` (a v3, v4, v5, v6 or v7 foodBox re-seeds to v12 through the real `SeedService`; the v8 case strips `weight_unit` first and asserts the liquids gain it; the v9 case holds the four OLD OI-626 rows and asserts the corrected ones; the v10 case strips `weight_unit` from the 16 ghee / oil rows and asserts they gain `ml`, OI-685; the v11 case tags the five OI-599 rows vegan again and asserts they end not vegan)

## See also

- `lib/features/ai_coach/CLAUDE.md` — AI breakdown card + tool dispatcher routing.
- `lib/core/services/CLAUDE.md` — `NutritionWriteService` + sync fan-out + counters.
- `supabase/functions/CLAUDE.md` — the `ai-proxy` request types `food_text_analysis`, `scan_meal` and `cart_auditor`. All three are `type` values on `ai-proxy`, **not** Edge Functions of their own; all three call sites are in `nutrition_provider.dart` (`AiBreakdownNotifier.analyse`, `ScanMealNotifier.scanImage`, `CartAuditorNotifier.analyseCart`).
- `docs/architecture/business-rules.md` — calorie/protein formulas.
- `docs/reference/food-database.md` — Hive food_database box (5K rows).
