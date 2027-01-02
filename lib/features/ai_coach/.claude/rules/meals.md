---
paths:
  - "providers/ai_coach_provider.dart"
  - "services/coach_meal_log.dart"
  - "services/conversational_log_handler.dart"
  - "services/tool_dispatcher.dart"
  - "widgets/coach_meal_items_view.dart"
  - "widgets/log_confirm_card.dart"
  - "widgets/tool_confirm_card.dart"
---

# Meals by coach

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_meal_log` (OI-493 Landing A) | `services/coach_meal_log.dart` `CoachMealLog.write`, the ONE coach meal writer, called by the tool (`_executeLogMealByText`, APPLY card) and the `log_food` tag (`ConversationalLogHandler._logFood`, auto-save card) -> `NutritionWriteService.logMeal` (`source: aiCoachTool`), then the badge check (a throw never fails a stored meal). Day = the IST day of the instant the meal was reported (the server intent's `createdAt`, the tag card's `createdAt`), never the payload date (the server refuses a non-today `date`); slot = the coach's named slot, else `inferMealSlot(at.toLocal())` (the screen's clock rule; `.toLocal()` is load-bearing, `createdAt` is UTC-flagged). Items: the parsed `items[]` with fibre, the food's amount in words (`amountText`, from the parsed `quantity`), 100 g sentinel unless the server resolved the item against a saved food (step 7: real `quantity_g` and the `unknown` marker, read through `savedFoodExtrasOf`) (`coachItemsFromParsedMeal`), or the tag's own estimate (`coachItemFromTag`; no `calories_estimate` = no card, `coach_food_tag_dropped_no_calories`). **OI-348 Landing 3b (b3f7a1, founder P5):** a tag may list `items[]` (`coachItemsFromTag`: one row per usable food, else the flat item; usable items alone are enough), both cards show one row per food (`CoachMealItemsView`) with the total `NutritionWriteService.mealTotals` stores (tool overrides via `coachToolOverrides`, never a cast), and the FOOD tag card waits for CONFIRM with no countdown, for at most an hour (`PendingLogAction.isStaleFood`, derived from `createdAt` + `nowWall()`; the tap refuses a stale card, which keeps SKIP; `dropStaleFood` runs on every reply (media, send, auth retry) and in `addActions`, removing stale idle ones, never one in flight via `ConversationalLogHandler.isInFlight`). Every coach site reads `meal_type` through `coachMealTypeOf` (never a cast); skipped `items[]` entries log `coach_food_tag_items_partial`. Kill switch `configBox['disable_coach_meal_items_card']` (closed box = fix ON) restores the one-line tool card and the 5 s food card; removal tracked on OI-529. Test `test/contracts/coach_meal_items_card_behavioral_test.dart`. A slot naming a snack ("snack", "Evening snack") is `snacks`. No AI-text counter unit. | the `nlog_` readers (names from `items[]`, never a top-level `food_name`: guard `nlog_food_name_reader_guard_test.dart`). Test `test/contracts/coach_vs_screen_meal_log_parity_test.dart` (run under Kolkata, UTC, Tokyo). **One tag, one write (Landing B, F4: a repeat is a second entry):** `ConversationalLogHandler.executeAction` keeps a STATIC in-flight map by action id (a handler is built per call), so a remounted card's countdown gets the running save; `LogConfirmCard._execute` captures the actions notifier before the await and marks + clears the action even when unmounted (`test/ai_coach/log_confirm_card_single_write_test.dart`). The coach tool needs no guard: `confirm` refuses a second APPLY or retry while the intent executes. |
