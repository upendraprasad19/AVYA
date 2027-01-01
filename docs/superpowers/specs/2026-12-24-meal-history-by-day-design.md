# Meals by day: design

Status: mock-up approved by the founder on 2026-12-24 (including LOG AGAIN TODAY). Two points below differ from the approved picture and wait for the founder: the amount line and the UNDO bar.
Mock-up: https://claude.ai/artifact/SPDHJDGDV1zb2z7RCyCaef

## Intent and why

The founder can go back and look at past workouts but not at past meals. The day's meals exist only in a sheet behind Insights & Trends, See full history, Consistency, a tap on a day: names and calories, no foods. Looking back should be one tap from today's meals, and it should make today's logging easier.

## Goals

- From TODAY'S MEALS, one tap goes to the day before, and a calendar jumps to any day.
- A past meal opens in place and shows its foods with protein and calories.
- One tap logs a past meal again today, with UNDO.
- Works offline, on web and Android, free for everyone (Nutrition History is free too).

## Non-goals

- Changing, moving or deleting a meal of a past day. It would touch streaks, targets and sync, and needs its own plan.
- Changing the summary ring, the History screen or its colours.
- Logging food into a past day.

## Anti-goals

- No red, no warning and no praise on a past day. Evidence is limited but points one way: red over-budget numbers went with guilt and shame (Eikey 2021, 24 women with eating disorder behaviours); journals that feel judging defeat themselves (Cordeiro 2015, 141 people); people avoid information they expect to be bad (Webb 2013).
- No number the app does not know. See "What is stored".

## What is stored (checked 2026-12-24)

- A logged meal is a row `nlog_*` in `nutritionBox`: stored totals, `items[]`, `meal_type`, `date` (IST), `created_at`, `entry_id`.
- **511 of 534 stored foods have a quantity of exactly 100 g. That is a placeholder**: the AI tab, the scan and the coach get "2 rotis" as text from the AI, the app shows it before saving and then drops it, and stores 100. 510 of those 511 names hold no number either. So the AMOUNT column of the approved picture would say "100 g" for almost every food, which is wrong.
- 14 of 70 slots with entry data hold more than one entry. 4 of 172 slots have a stored total that differs from the sum of the foods (an edited meal). 1 of 172 has no foods at all.

## Behaviour

1. The section title row carries day before, calendar, day after. Day after is off on today. Day before is off on the first day with a meal.
2. The title reads TODAY'S MEALS, YESTERDAY'S MEALS, or MEALS · TUE 22 DEC.
3. A past day shows one line: `1,715 of 2,000 kcal · 105 of 140 g protein`, against the target in force on that day. No comparison is shown when the day was barely logged (the app's own `partial` rule), when no target is known, or when the target of that day was never recorded. Then it reads `270 kcal · 5 g protein logged`.
4. The four slots always show. An empty slot says "Nothing logged". A day with nothing says "Nothing logged on this day."
5. A tap opens one meal at a time: food, protein, calories, then the total that was stored. A protein value the user never entered shows `?`. When the stored total and the foods differ, a quiet line says so.
6. **Amount (differs from the picture):** a small line under the food's name, only when the app knows it. Exactly 100 g is never shown. Until the second part is in, an own food in ml reads in grams, as it does elsewhere in the app.
7. LOG AGAIN TODAY copies the whole slot of that day into the same slot of today, with exactly the stored totals, as one save. It is offered only when the whole slot can be copied: a meal stored without its foods (1 of 172 slots) shows no button. The app goes back to today and shows the bar it already uses after a delete, with UNDO for 10 seconds (**differs from the picture**, which had the note above the meals; the bar is visible wherever the page is scrolled).
8. BACK TO TODAY under the meals. LOG FOOD always logs to today and goes back to today. Leaving the tab goes back to today.
9. The calendar marks days with meals with a gold dot. Days after today and before the first meal are off.

## Approaches

| | What | Trade-off |
|---|---|---|
| A, picked | The day changes inside the Nutrition screen, only for the meals section | One tap away; the ring stays today's, so nothing else has to follow the day |
| B | The whole Nutrition screen follows the chosen day (`selectedDateProvider` exists for it) | The ring, water, targets and every log button would then show or write another day; much larger, and a meal could land on the wrong day |
| C | Improve the existing History day sheet only | Smallest, but it stays four taps away, which is the complaint |

The founder picked A by approving the picture.

For LOG AGAIN: copying the stored row (picked) keeps the stored totals. Calling `logMeal` per entry would recompute carbs, fat and fibre from the foods and lose a hand edit, and two entries would be two saves.

## Second part, if the founder wants it: remember the amount

From then on a food logged with the AI, the scan or the coach keeps the AI's own words ("2 rotis"), and the past meal shows them. Older meals stay without an amount; it cannot be recovered. It changes what a logged food stores and what the sync sends (an optional key in the existing `entries` json, as step 6d-ii did for the unknown markers, no migration). Own plan and own pull request.

## Left to the builder

Widget split, exact paddings within the Wardroom tokens, test file layout.
