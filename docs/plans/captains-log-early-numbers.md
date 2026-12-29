# The coming cards say what is known so far

Founder, 2026-12-29, looking at the web app: the cards DAILY BURN and USUAL STEPS under WHAT'S COMING show a bar, but no calories and no steps ("seeing that, I cannot appreciate any calories"). They agreed to the wording below the same day. Tier M, inline, one worktree (`early-numbers`), app code only.

## What changes

A card that cannot be shown yet (`needsMore`) gets one more line, above its bar, when the app already knows a number:

| Card | Line |
|---|---|
| Daily burn, by the formula | `For now the app plans with about 2,700 kcal a day, from your height, weight, age and activity. Your own number comes from your logs.` |
| Daily burn, while an accepted correction counts | `For now the app plans with about 2,500 kcal a day, learned from your earlier logs.` |
| Usual steps | `So far about 950 a day, from 3 days.` |
| Usual sleep | `So far about 6h 50m a night, from 3 nights.` |

The bar, the count and the sentence of what is needed stay. No chip: it is not a reading.

## How

- `CaptainsLogEntry.early`, a new field beside `reading`, never set for another state. Its own field on purpose: `reading` of steps and sleep means "known" to the Progress Review and the coach, and neither may state an early number.
- Steps and sleep: the reading the entry would have, with the rounding it has (`_usualEntry`). Also when the count is full and something else is missing (a phone that has not checked the days, always so on the web; no day in the last week): from 9 days with a number to 10 without one would be a step back.
- Burn: `plannedBurnOf(profile)` in `target_inputs.dart`, the one adapter that reads the correction's keys: the stored `tdee`, which MY TARGETS and the Nutrition screen show as TDEE, to the nearest hundred, and whether the user's own correction is in force (`burnCorrectionInForce`). Nothing is worked out again. Null for a missing or damaged value.
- No number under the app's calorie floor is printed (the entry's rule since AS4a-1): the line is then left out.
- The entry itself still exists only where `burnShownFromKg` allows it: nobody under 18 or underweight without a goal to gain sees it.
- While the account's rows may not be on this phone yet and nothing is counted, the card says only what it will tell, so no early line either.

## Not changed

- The burn entry that is no number (`tooFast`, `doesNotFit`) stays without one: it is not a coming card, and a formula's number beside "your logs do not add up" would read as the answer.
- Training days, protein, usual foods, lifts, weight and food logging: their early state is a count or needs a comparison; there is no honest single number.
- Coach, Progress Review, Home's news: they read `known` entries only.

## Who sees what

Day 1: the burn card names the number the app plans with, for a free and a PRO user alike. Week 1: usual steps and sleep say the middle of the days so far. Week 2 to 4: steps from 10 days, sleep from 14 nights and the burn from 14 food days and 8 weigh-ins become readings and the early line goes.

## Tests

Words, rounding, one day and several, a full count that is still shut, the floor, a correction in force and at rest, a damaged `tdee`; the provider from the real boxes; the card (order, large text, rows not back yet); the review's findings and the coach's block without the early number.

Ten breaks (the floor, the state, the usable check, an early number in `reading`, rows not back, a correction at rest, not handed in, not followed, the two sentences swapped, a damaged number): each red, 2026-12-29.
