# The coming cards say what is known so far

Founder, 2026-12-29, looking at the web app: the cards DAILY BURN and USUAL STEPS under WHAT'S COMING show a bar, but no calories and no steps ("seeing that, I cannot appreciate any calories"). They agreed to the wording below the same day. Tier M, inline, one worktree (`early-numbers`), app code only.

## What changes

A card that cannot be shown yet (`needsMore`) gets one more line, above its bar, when the app already knows a number:

| Card | Line |
|---|---|
| Daily burn, by the formula | `For now the app plans with about 2,700 kcal a day, from your height, weight, age and activity. Your own number comes from your logs. This is not your calorie target.` |
| Daily burn, while an accepted correction counts | `For now the app plans with about 2,500 kcal a day, learned from your earlier logs. This is not your calorie target.` |
| Usual steps | `So far about 950 a day, from 3 days.` |
| Usual sleep | `So far about 6h 50m a night, from 3 nights.` |

The last sentence of the burn lines came from both reviewers (2,700 is what the body burns; the target of someone on a cut is lower) and is the one the finished card uses. The bar, the count and the sentence of what is needed stay. No chip: it is not a reading.

## How

- `CaptainsLogEntry.soFar`, a new field beside `reading`, never set for another state. Its own field on purpose: `reading` of steps and sleep means "known" to the Progress Review and the coach, and neither may state an early number.
- Steps and sleep: the reading the entry would have, with the rounding it has (`_usualEntry`). Also when the count is full and something else is missing (a phone that has not checked the days, always so on the web; no day in the last week): from 9 days with a number to 10 without one would be a step back.
- Burn: `plannedBurnOf(profile)` in `target_inputs.dart`, where a stored profile is read for the formula: the stored `tdee`, which MY TARGETS and the Nutrition screen show as TDEE, to the nearest hundred, and whether the user's own correction is in force (`burnCorrectionInForce`). Read from the box, as those two do; the profile in memory says when to look again, and after a restore the food history does. Nothing is worked out again. Null for a missing or damaged value.
- No number under the app's calorie floor is printed (the entry's rule since AS4a-1): the line is then left out. The same above 6,000 (`kBurnMaxKcal`), and for a damaged count of steps or nights: a stored value that is no number fails nothing.
- The entry itself still exists only where `burnShownFromKg` allows it: nobody under 18 or underweight without a goal to gain sees it.
- While the account's rows may not be on this phone yet and nothing is counted, the card says only what it will tell, so no such line either.

## Not changed

- The burn entry that is no number (`tooFast`, `doesNotFit`) stays without one: it is not a coming card, and a formula's number beside "your logs do not add up" would read as the answer.
- Training days, protein, usual foods, lifts, weight and food logging: their early state is a count or needs a comparison; there is no honest single number.
- Coach, Progress Review, Home's news: they read `known` entries only.

## Who sees what

Day 1: the burn card names the number the app plans with, for a free and a PRO user alike. Week 1: usual steps and sleep say the middle of the days so far. Week 2 to 4: steps from 10 days, sleep from 14 nights and the burn from 14 food days and 8 weigh-ins become readings and the early line goes.

## Limits, stated

- With a body fat value the formula works from weight, body fat and activity; the line still says height and age.
- Steps no phone has checked again (always so on the web) can hold a day that was read before it ended, so the middle can be a little low. The line says "so far" and "about", and the sentence under it says what is missing.
- One day or one night is stated as "from 1 day". Sleep looks back 28 days, steps 14; older data gives no card.

## Tests

Words, rounding, one day and several, a full count that is still shut, the floor, a correction in force and at rest, a damaged `tdee`; the provider from the real boxes; the card (order, large text, rows not back yet); the coach's block without it. The Progress Review reads `reading` of known entries, and the tests hold `reading` empty.

Ten breaks (the floor, the state, the usable check, an early number in `reading`, rows not back, a correction at rest, not handed in, not followed, the two sentences swapped, a damaged number): each red, 2026-12-29.

## Review round 1 (2026-12-29, commit 2d5881098, all checks of GitHub green)

Plan seat: `needs-changes`, 3 P2, 5 P3. Code review: 2 P2, 3 P3. No P0, no P1; both found that nobody gets a number who should not, and that no reader repeats one. Folded: the sentence about the target; bounds for damaged values, with tests; the field is `soFar` (it was `early`, a name lift progress has); the line is body text in bold, not the size of a finished reading; the profile is followed per hundred, not per kilocalorie; the coach's test this plan promised; the registry and the rules file; the limits above.

## Review round 2 (2026-12-29, commit 976f223f1, all checks of GitHub green)

`converged`: no P0, P1 or P2, 5 P3, all folded: the number comes from the box, since a restore does not refresh the profile in memory (with a test); tests for the spoken label, the order and hidden steps while rows may be missing; a bound of its own for sleep and for steps, and nothing at or under 0; no overflow of a huge `tdee`; two stale sentences. Twelve more breaks over the two rounds, each red; a thirteenth (a second signal for the restore) changed nothing, so that line went.
