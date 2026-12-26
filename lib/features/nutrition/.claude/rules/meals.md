---
paths:
  - "providers/meals_by_day_provider.dart"
  - "providers/nutrition_provider.dart"
  - "screens/nutrition_screen.dart"
  - "services/meal_slot_inference.dart"
  - "services/move_meal_flags.dart"
  - "services/past_meals.dart"
  - "widgets/ai_breakdown_card.dart"
  - "widgets/barcode_scan_sheet.dart"
  - "widgets/custom_food_sheet.dart"
  - "widgets/edit_macros_sheet.dart"
  - "widgets/food_item_tile.dart"
  - "widgets/food_logger_section.dart"
  - "widgets/log_action_row.dart"
  - "widgets/log_food_modes/**"
  - "widgets/log_food_sheet.dart"
  - "widgets/meal_day_picker_sheet.dart"
  - "widgets/meals_by_day_section.dart"
  - "widgets/move_meal_sheet.dart"
  - "widgets/past_meal_card.dart"
  - "widgets/saved_meals_section.dart"
  - "widgets/scan_meal_section.dart"
  - "widgets/todays_meals_card.dart"
---

# Logging, moving, repeating and deleting a meal

## What lives here

- `log_food_sheet.dart` — the single bottom sheet for logging food (5 tabs: AI / Scan / Cart / Barcode / Search), replacing the retired `log_to_slot_sheet.dart` (deleted 2026-09-20, obs 5). `showLogFoodSheet(context, {initial, lockedSlot})`; when `lockedSlot` is set it seeds `mealTypeProvider` to that slot on open via a deferred `addPostFrameCallback` and retitles to "LOG TO {SLOT}" — the title then TRACKS the live provider value for the rest of the sheet's lifetime (corrected 2026-09-20, diagnose e1c5b8: previously read the static `lockedSlot` param and went stale if a tab's own selector moved the write destination).

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `food_log_delete_with_undo` | `nutrition_write_service.dart` `deleteLog(allowUndo:)` + `restoreLastDeleted(expectedKey:)` / `restoreFoodLog` (soft-delete + restore-on-tap; audit-fixwave F12 — was mis-named `deleteWithUndo`). OI-493 Landing B: `restoreLastDeleted` restores only the key its snackbar deleted (the stash holds the LATEST delete, so after two deletes the first UNDO is a no-op); `deleteLog` records the Hive owner per deleted key and both UNDO paths refuse across an owner change or a null owner; an UNDO whose key was taken meanwhile lands on the first free occurrence, on a copy. Since a6c4e2 (slot sync) both also refuse when the entry is already back or when an id-less snapshot predates the re-baseline (`nslotUndoRefusal`), never a duplicate. Since OI-676 (`5f1c9e`) both also refuse once the delete is older than `NutritionWriteService.kUndoWindow` (30 s; a clock stepped back reads as expired), because every UNDO `SnackBar` now says `persist: false` (Flutter 3.41.4 makes an action bar persistent and ignores `duration`; gate `check_snackbar_action_persist.dart`: a new `SnackBar(... action:)` without `persist: false` fails). Tests `undo_window_behavioral_test.dart`, `action_snackbar_dismisses_test.dart`. | the nutrition meal-list dismissible (`TodaysMealsCard`). |
| `saved_meals` | `nutrition_write_service.dart` `saveMealAsTemplate` (audit-fixwave F12 — was mis-named `saveMeal`). **`times_used` is owned by `NutritionWriteService.relogSavedMeal`** for BOTH formats (`meal_*` templates and legacy `saved_meal_*`), and a re-save keeps it — diagnose `a8e3f1`; the bump used to sit in `SavedMealsNotifier`, which only legacy rows reach. | `saved_meals_section.dart` quick-log + most-used sort. |
| `logged_item_amount_text` (2026-12-24, `docs/plans/food-amount-text.md`) | The amount in words ("2 rotis") the AI tab (also after its numbers were corrected), the scan (only while all six fields of the food are untouched: that screen does not show the amount) and the coach were given; `logFood` writes "250 ml" for a food in ml. A new writer that knows an amount in words passes `FoodItem.amountText`. | `services/past_meals.dart`, before the grams. Tests `logged_amount_writer_to_reader_test`, `scan_amount_test`. |
| `meals_by_day` + `meal_relog` (2026-12-24, `docs/plans/meal-history-by-day.md`) | LOG AGAIN TODAY: `NutritionWriteService.relogMeals` / `undoRelog` (copies of the stored rows, all or none; `lib/core/services/CLAUDE.md`), called only through `mealReloggerProvider`, which also refreshes the weekly chart. | `MealsByDaySection` (the title with its arrows and calendar, `today:` = the unchanged `TodaysMealsCard`, else a past day) <- `pastDayProvider` / `mealDaysProvider` <- `services/past_meals.dart` (pure). The chosen day is `mealsViewDayProvider` (null = today): ONLY this section follows it, never `selectedDateProvider`; `MealsDayResetWhenHidden` around the whole list and LOG FOOD take it back to today. A past day is view only and never judged by a colour (no `bad` / `warn` / `ok`, no status label; the History screen keeps its own). A quantity of exactly 100 g is a placeholder: never print it as an amount. Tests `past_meals_test`, `meals_by_day_provider_test`, `meals_by_day_section_test`, `meals_by_day_on_screen_test`, `meal_relog_writer_to_reader_test`. |
| `nutrition_log_retag` (obs 1, 2026-09-20) | `nutrition_write_service.dart` `moveMealLog({logKey, newMealType, macroUpdates})` — rekeys the `nlog_*` row (meal_type is embedded in the key) rather than a field-only update, writing the FIRST FREE occurrence at the destination (OI-493 Landing B: a slot already holding the same meal keeps two entries; the collision MERGE of diagnose `a3f6c9` / `d9a3f7` is removed), clamping totals AFTER `macroUpdates`. The row keeps its `entry_id`, so the slot sync (`nutrition_slot_sync`, a6c4e2) moves it on every device; the old LOCAL-ONLY residual returns only under the kill switch `disable_nutrition_slot_sync`. | Edit Macros sheet's meal-slot selector (`nutrition_screen.dart`); `TodaysMealsCard` re-buckets by the new `meal_type`. |
| `nutrition_item_move` (step 5b, OI-558 item 6, plan `docs/plans/move-meal-item.md`) | `nutrition_write_service.dart` `moveMealItem({logKey, itemIndex, newMealType, expectedName, expectedQuantityG, expectedKcal})`: moves ONE food of a combined entry to another slot as a NEW entry (own `entry_id`; the source's date, source and `created_at`). The entry's STORED totals are split by `splitMealRows` (pure: per field `moved = clamp(round(S * v / V), 0, S)`, `source = S - moved`, so the day total never changes, also for an AI override or an Edit-Macros edit); both rows get the same new `logged_at`; ONE `putAll`, NEW row first (a torn disk write can leave the food in both places, never in neither). The expected name, quantity and kcal are checked against `items[itemIndex]` (`item_changed`: a stale index never moves another food); a one-food row delegates to `moveMealLog`. `moveMealLog` and `moveMealItem` share `destinationKeyFor` (the stored IST date STRING, never `DateTime.parse`, diagnose `5b2d71`) and `moveMealLog` holds a synchronous in-flight claim (`move_in_progress`); its write order stays `await put; await delete` (starting both together loses the food when the put fails). Kill switch `disable_move_meal_item` (`MoveMealFlags`, OI-584). A split is NOT re-combined by moving the food back (OI-585). | `TodaysMealsCard` MOVE chip + long-press item -> `widgets/move_meal_sheet.dart` (writer calls injected from `nutrition_screen.dart` `_showMoveSheet`, which also refuses when the Hive owner changed); the slot sync pushes the source as an update and the new row as a new entry. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A double tap logs a meal twice (OI-493 Landing B) | Since the same meal twice is two entries, every log control goes through `SingleFlight.run(key, op)` (`lib/core/utils/single_flight.dart`, a STATIC set, so a remounted widget shares it; widget `_saving` flags start fresh on a remount). Keys name the write identity (`search|<food>|<grams>|<slot>`, `recent|...`, `barcode|...`, `aitext` inside `AiBreakdownNotifier.saveMeal`, `scan`); a null run shows nothing (AI text: `WriteResult.inFlight` -> a neutral "Saving meal…"). A NEW log control takes the same guard. The saved-meal sheet pops its route before relogging (no window). | `nlog_repeat_adds_entry_behavioral_test.dart` R7 |
| Meal-slot time-of-day inference drifts across call sites | The current meal slot has exactly ONE source of truth: `mealTypeProvider` (`nutrition_provider.dart`). Before 2026-09-20, `search_mode_body.dart` and `barcode_scan_sheet.dart` each carried their own inline `_mealTypeForNow()`-style time-window inference, independently of `mealTypeProvider` and of each other — so opening "LOG TO LUNCH" → Search or Barcode tab could silently log to whatever time-of-day inferred instead of the tapped slot. Both now read `ref.watch`/`ref.read(mealTypeProvider)` exclusively; never reintroduce a local time-of-day inference in any nutrition logging surface. The Search tab's LOGGING TO chip (All and Recent; programme step 5a, diagnose `c5a9e3`) is a `MealSlotChip` writing `mealTypeProvider.notifier.select`, the same as the AI and scan tabs. | diagnose `2026-09-20-meal-slot-inference-drift-1261a4`, `c5a9e3` |
| A split must ALLOCATE the stored totals, never recompute them from the items | Every reader sums the entry's STORED `total_*` (`totalMacrosForDate`, the card, the coach `meals_today`), and a stored total is not the item sum for an AI-logged or Edit-Macros-edited entry. `splitMealRows` gives each row its share of the stored total and the source the remainder, so the day total is exactly unchanged (fractional totals only for a cloud-restored row, under 0.5 per row). A mutant that recomputes the source from its items reddens T1. | `move_meal_item_behavioral_test.dart` |

## Tests pinning the rules here

- `test/contracts/food_log_delete_with_undo_writer_to_reader_test.dart`
- `test/contracts/saved_meals_writer_to_reader_test.dart`
- `test/contracts/nutrition_log_retag_writer_to_reader_test.dart` (`moveMealLog` rekey; two entries stay two at the destination; clamp after `macroUpdates`)
- `test/contracts/move_meal_item_behavioral_test.dart` (`moveMealItem`: day totals conserved for fractional / AI-override / Edit-Macros / zero-kcal rows, identity guard, one `putAll` new row first, failed write leaves both rows, shared key rule; mutation-proven, 26 writer mutants), `test/widgets/move_meal_sheet_test.dart` (30 sheet, card and wiring mutants), `test/contracts/move_meal_wiring_test.dart` (flag, owner rule, screen wiring pins), `test/sync/nutrition_slot_split_test.dart`
- `test/contracts/nlog_repeat_adds_entry_behavioral_test.dart` (OI-493 Landing B: repeats, UNDO, move, migrator, one tap / one tag one write, zero override, the cloud residual)
- `test/widgets/log_food_sheet_locked_slot_test.dart` (header tracks the LIVE `mealTypeProvider` value, not a frozen `lockedSlot` — corrected 2026-09-20 round-2 review: the title is reactive, not durable/static; also pins that opening unlocked re-infers the current time-of-day slot rather than keeping an earlier locked sheet's leftover value)
- `test/widgets/log_food_sheet_search_respects_locked_slot_test.dart` (Search tab honors `mealTypeProvider`, not wall-clock time; the LOGGING TO chip on All and Recent, hidden on Saved Meals, and a picked slot is where the tap logs)
- `test/contracts/nutrition_number_fields_test.dart` (number-field 3b, 2026-12-14: every nutrition number field is the shared `WardNumberInput`; Edit Macros, the scan editor and `typedFields` parse with `parseNumberInput`, so a sign, an exponent or a word is never a value (4f7a3c); the diet portion sheet follows the box only within 1..2000 g, otherwise Add is disabled, the suffix warns and the name and macro line dim at 0.45 while keeping the last valid amount (2d8e5b); custom food takes a comma as a dot and refuses rather than cuts (6a1c4f))
- `test/widgets/edit_macros_sheet_retag_test.dart` (Edit Macros sheet's meal-slot selector), `test/widgets/edit_macros_unknown_test.dart`, `test/contracts/logged_unknown_behavioral_test.dart`, `test/contracts/logged_unknown_rules_test.dart` (the logged-unknown marker, step 6d-i)
