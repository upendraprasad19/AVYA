---
paths:
  - "_shared/chat_dedup.ts"
  - "_shared/completion_tile_routing.ts"
  - "_shared/custom_name_rules.ts"
  - "_shared/food_parser.ts"
  - "_shared/gemini.ts"
  - "_shared/log_set_bounds.ts"
  - "_shared/meal_ask.ts"
  - "_shared/tool-loop.ts"
  - "_shared/tools/**"
  - "ai-proxy/index.ts"
---

# The coach tools and the tool loop

## What lives here

- `_shared/completion_tile_routing.ts` (coach workout parity S3, OI-492): owns the tile consts (`CAPABILITY_REQUEST_COMPLETION_TILE`, `REQUEST_COMPLETION_TILE_TOOL_NAME`, `AUTO_RUN_INTENT_TYPES`, `TILE_SURFACING_TOOL_NAMES`), the routing block, the write-claim addendum, `applyCompletionTileKillSwitch` and `memoryIntentSummary`; imports nothing from `_shared/tools/`.
- `_shared/meal_ask.ts` (coach one-rule Batch 5 PR 2, OI-650, diagnose `b5b650`): `forcedFirstToolFor` decides, once per chat request in `ai-proxy`, whether the FIRST tool round must call `suggestMeal`: only a PRO caller, a message that is nothing but a meal ask (`isClearMealAsk`: one grammar anchored at both ends, no deny list) and a known budget of 50 to 3000 kcal. `runToolLoop({ forceFirstTool })` passes `forcedFunction` to `geminiChatWithTools` on round 0 only and only for a tool the request offers (mode `ANY` with the one name; every other request is `AUTO`). A forced attempt that answers a plain HTTP 400 is re-sent once unforced, and only an unforced success turns forcing off for the isolate (`forcedFunctionRefused`). A forced attempt that comes back with no reply (an empty candidate, `MALFORMED_FUNCTION_CALL`; not a deterministic content block) is re-sent once unforced too, flag untouched. Logs: `suggest_meal_forced=` (asked, ai-proxy size line), `[tool-loop] forced_first_tool=applied|not_applied` (sent). Switch `DISABLE_SUGGEST_MEAL_FORCE` (exactly `"true"`); removal of it and of `DISABLE_SUGGESTMEAL_OWN_FOOD_REACH`: OI-698. Pins: `_shared/{meal_ask,gemini_forced_function,tool-loop_forced_first_tool}_test.ts`, `test/contracts/coach_meal_ask_wiring_test.dart`.
- `_shared/tools/` — AI coach tool implementations (`logSet`, `logMealByText`,
  `logPR`, etc.). Imported via `from "../_shared/tools/..."` (parent dir — NOT `./_shared/`).
  `logMealByText` refuses a `date` other than today's IST date (`.refine`, the message reaches the model as
  `invalid_args`; the client logs on the intent's `createdAt` day and ignores the field) and `food_parser.ts`
  `normaliseParsedItems` gives every item a finite `fiber_g` >= 0 (OI-493 Landing A).
  `_shared/tools/iso_date.ts` (`ISO_DATE`, `isRealCalendarDate`, `REAL_DATE_MESSAGE`) is the ONE real-calendar-date
  rule for a tool date field (`swapWorkoutDays`, `scheduleTemplate`; Landing 2b B-pass; since Landing 3d-i, b4d2e6, every
  other date field too: `getPRTimeline`, `getNutritionHistory`, `shortenWorkout`, `rescheduleWeek`, `generateHotelWorkout`,
  `switchGoal`, `regeneratePlanBlock`): shape AND a real day, via `.refine` placed BEFORE `.optional()`, so the model gets
  `invalid_args` (built by `tool-loop.ts` `invalidArgsDetails`) instead of the client rolling `2026-02-30` over to March 2.
  A new tool date field uses it (pin: `_shared/tools/__tests__/date_fields_real_day_test.ts`). A WEEK-START field also takes
  `isMondayIfRealDate` / `MONDAY_MESSAGE` (`rescheduleWeek.weekStart`; the app reads seven days from it as the Monday).
  **A `null` the declaration allows is "not sent" (Landing 3d-iv, c8e1f4):** `zodToGemini` declares every `.optional()`
  field `nullable: true`, so `runToolLoop` validates `nullAsAbsent(tool.schema, call.args)` (`_shared/tools/null_as_absent.ts`):
  a `null` on an optional or defaulted, NON-nullable field is left out (a default then applies), recursively through
  objects, arrays and the Optional/Nullable/Default/Effects wrappers; a `.nullish()` field keeps its `null`, a required
  one is still refused; a key not in the shape is kept, and only the shape's OWN keys are fields (`Object.hasOwn`: a model
  key `constructor` must not read `Object.prototype`). A new object (the `invalid_args` log keeps `call.args` as sent);
  any throw = the args as sent.
  So a new optional field needs no `.nullish()`. Pin: `_shared/tools/__tests__/null_as_absent_test.ts`.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_card_outcome` (server half, OI-663, `6c3d9e`) | `_shared/tool-loop.ts`: the `queued` log record of an APPLY card carries `intent_id` and `intent_type` (the intent's own; `ToolCallRecord` in `_shared/tools/types.ts`), stored by `ai-proxy` in `ai_coach_interactions.tool_calls`. The tile record and the `legacy_log_actions` marker carry neither. The status stays `queued`, so `chat_dedup.ts` still never replays such a row. Additive, no switch. | the function `set_coach_card_outcome` (the app's call) adds `outcome` / `outcome_at` to that element; the app's restore reads them (`lib/features/ai_coach/CLAUDE.md`). Pin: `_shared/tool-loop_intent_id_record_test.ts`. |
