# AS4b-2: a diet plan from the foods you eat often (N4), dark

Date: 2026-12-23 (v4, after the confirming pass). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS4b (N4), §4, decisions 12 (one tap), 14 (changes stay), 16 (a nutrition change gets a way back) and 18. N3 (the protein-short meal) is the next landing (AS4b-3). Tier M at `account`. Execution mode: inline, one worktree, one PR, written on the merged result of AS5b-3 (it changes the same proposal files). Two plan reviews, then a code review.
Flag: `enable_learned_diet_plan` (configBox, default OFF; needs `enable_proposals`, which needs `enable_captains_log`). No migration, no Edge Function, no sync file.
Name: **usual foods**, the Captain's Log's word. "Own foods" already means the foods a user created (`food_search_own_foods`).
Overlap the design asked to check: OI-651 (the diet strategy's own wording) and OI-508 (the legacy generator) are untouched; the legacy generator gets nothing.
**A departure from the design's row:** it names the saved plan as the mark of an accept. Here the mark is the decision log, as for T3 and T4. The accept builds and saves nothing, so a plan the user saved is never replaced or hidden. N3 will be the card that saves one.

> **Since 2026-12-28 (OI-783, `docs/plans/my-foods.md`):** mixed vegetables match Mixed Sabzi and Mixed Veg Curry, the screen marks the usual foods with a star, and the line counts them.

## What exists (read 2026-12-23)
- `CuratedDietPlanGenerator.generatePlan(DietPlanInputs)`: samples 40 days (200 for a food type with slot needs) from a catalog of 179 foods (150 for a Balanced non-veg plan, 48 for Keto), each place filled by a uniform `rng.nextInt` pick among what fits, sizes the portions exhaustively, keeps the best day by calories, protein, fibre and carbs. Same seed, same plan; goldens pin it byte for byte. `_normalised` copies the inputs field by field.
- `topFoods(rows, fromDay, toDay)` with its `favourites` (logged on 3 or more days, most days first) and `favouriteFoodsConfidence`. A food of a known family carries the family's name (`Egg`, `Chicken`, `Dal`, `Curd`), any other its most used spelling. The Captain's Log shows them per meal.
- The Diet Plan screen loads the saved plan when it matches the food type, the strategy and the Supplements state, else builds one from the day's seed; Regenerate moves the seed. Free for everyone (Low carb and Keto are PRO). The saved plan syncs whole and gives the hints on empty meals.
- The suggestion card, its log and its PRO gate (AS3a, AS3b); T3 and T4 keep their effect in the log alone and read it at build time. `ProposalCode.n4` is reserved; nothing raises it.

## Measured (`docs/plans/athlete-state-as4b2-measure.*`: the test, the prototype's diff, the output)
On the real food table, 18 made-up users (their food names are the ones the live test accounts log most), all three strategies, 40 seeds each, with D1's match and D2's rule as written below (measured again after round 2 changed the match: the same numbers; every catalog food finds itself). "Places": how many of the day's required places their foods fill at once (D4). Those with 4 or more:

| User, Balanced | places | usual foods, today to new | protein, worst day | protein, mean | fibre, mean |
|---|---|---|---|---|---|
| 22 foods | 8 | 32% to 62% | 0.95 to 0.94 | 0.99 to 0.99 | 1.13 to 0.98 |
| 7 foods, vegan | 8 | 24% to 54% | 0.87 to 0.93 | 0.94 to 0.98 | 2.12 to 2.04 |
| dal, rice, curd, banana, veg | 7 | 21% to 56% | 0.91 to 0.94 | 0.98 to 0.98 | 1.86 to 1.99 |
| fish curry, rice, dal, curd, papaya | 7 | 20% to 59% | 0.96 to 0.95 | 1.02 to 1.03 | 1.15 to 1.02 |
| 8 foods, veg, cutting | 7 | 22% to 51% | 0.71 to 0.71 | 0.79 to 0.82 | 1.28 to 1.31 |
| 9 foods, south Indian veg | 7 | 21% to 46% | 0.87 to 0.90 | 0.95 to 0.97 | 1.97 to 1.91 |
| eggs, roti, dal, curd, banana, eggetarian | 7 | 23% to 43% | 0.89 to 0.86 | 0.96 to 0.94 | 1.33 to 1.49 |
| chicken, rice, eggs, banana, oats | 6 | 19% to 44% | 0.95 to 0.93 | 1.00 to 1.00 | 1.46 to 1.35 |
| 8 foods, non-veg | 5 | 23% to 45% | 0.95 to 0.94 | 0.99 to 0.99 | 1.13 to 1.03 |
| 5 foods, non-veg | 5 | 26% to 41% | 0.95 to 0.95 | 1.01 to 1.01 | 1.20 to 1.05 |
| poha, rice, dal | 5 | 17% to 39% | 0.94 to 0.94 | 1.00 to 1.02 | 1.56 to 1.79 |
| paneer, dal, roti, apple | 5 | 13% to 30% | 0.80 to 0.85 | 0.89 to 0.93 | 1.88 to 1.99 |
| rice, dal, roti | 5 | 10% to 27% | 0.94 to 0.95 | 1.02 to 1.04 | 1.33 to 1.41 |
| 7 foods of a Low carb eater | 5 | 18% to 37% | 0.94 to 0.94 | 0.99 to 1.00 | 1.06 to 1.07 |
| roti, two sabzis, curd, milk | 4 | 9% to 35% | 0.91 to 0.95 | 0.98 to 0.99 | 1.86 to 1.71 |
| eggs, rice, curd | 4 | 18% to 32% | 0.95 to 0.95 | 1.01 to 1.00 | 1.20 to 1.03 |

With 4 or more places on Low carb (12 users): 6 to 37% today, 21 to 70% new; protein between 0.05 lower and 0.07 higher on average, on the worst day up to 0.11 lower. The shake of the Supplements switch fills what a plan misses, by its own rule, as now. On Keto (2 users): from 44% to 55% and from 36% to 49%, protein 0.02 higher. Calories stay within 0.86 to 1.07 of the target (today 0.81 to 1.08). Fibre on the worst day: Balanced up to 0.50 lower and never under 0.77, Low carb up to 0.07 lower, Keto as today. Nothing fell back; 40 of 40 seeds give different plans (39 of 40 once, on Keto). Under 4 places: never more than 28%.
So: from 4 places on, 1.25 to 5.3 times as many items the user usually eats, at the same targets.
**What did not work first:** always taking a usual food when one fits. On Low carb it cost the veg users up to 0.27 of their protein, on Keto one user fell back to the legacy generator in 13 of 20 seeds.

## D1. The match (`usual_foods.dart`, nutrition/services, pure)
`usualCatalogFoods(names, catalog)` gives, for each of the user's food names, the catalog foods it stands for:
1. A name with a family (`foodFamilyOf`, the Captain's Log's own fold) is every catalog food of that family. A name without a family never matches a food that has one (`Drumstick`, the vegetable, is no chicken).
2. Else the foods with the same words (`Dosa` is Dosa (Plain), `Dates` is Dates (Khajoor)).
3. Else those that hold all its words and end in the same word (`rice` is the six rices, `paratha` the four; `onion` is no Onion Dosa).
Words: `foodTokens(foodNameKey(name))`, each without a plural s, without cooking and serving words (cooked, boiled, steamed, grilled, roasted, raw, whole, wheat, plain, fresh, homemade, bowl, cup, plate, katori, piece, small, medium, large); `chapati` and `chapathi` read `roti`, `omelette` and `omelet` read `egg`, `chaas` reads `buttermilk` (code review). No fuzzy matching, and no match of a longer name by a word inside it (round 2: `Gulab Jamun` became the fruit). What matches nothing is not used (design): `mixed vegetables`, `veg biryani`, `butter roti`.
The fold itself gets seven patterns with no family, each placed right before the family it now falls into, so a name with a second food keeps that one (`Chicken fried rice with soy sauce` is Chicken): `milk tea`, `dairy milk`, `milk cake` before Milk, `fish oil` before Fish, `soy sauce` and `soya sauce` before Soya, `dal moth` before Dal. `cottage cheese` becomes a second pattern of Paneer. It is the one rule of the Top foods list, the Captain's Log and this match, so all three get it. (The prototype had them all before Chicken; none of the measured names tells the two apart.)
The names: `topFoods(...).favourites` over the 28 days before today (the Captain's Log's window, `loggingConsistency`), all meals together, limit 20. Per meal was considered: the catalog's roles already keep a food to its meals, and four short lists fill fewer places than one. So the card can name a food the Captain's Log shows at another meal, or not at all; N3 is about one meal and says in its plan which list it reads.

## D2. The generator
`DietPlanInputs.usualFoods` (`Set<String>`, default empty), copied by `_normalised`.
- The set is first cut to the plan's own pool (food type, strategy); empty after that is empty.
- One draw function replaces the two `options[rng.nextInt(options.length)]`: with usual foods among the options it takes one of them with the sample's chance, else any.
- The chance goes round 1.0, 0.6, 0.3 over the samples, so the best-of choice sees days with many and with few.
- The day score gains `0.3 × (1 − share of the day's items, those with a portion, that are usual foods)`: 30 points more of usual foods weigh as much as 4.5% of the protein target.
- A type without slot needs samples 120 days instead of 40; the others keep their 200.
**Empty set: the same draws in the same order and the same score, so every plan of today is byte-identical (the goldens prove it).** Food type, strategy, caps per family, no shared key ingredient, slot needs and portions hold as they are. The legacy fallback ignores it.

## D3. On, and the way back
`usualFoodsOn(decisions)`: the latest N4 answer is an accept. The key of the card and of every answer is `n4`; the payload is empty. Nothing expires it, because the foods themselves follow the last 28 days. PRO running out does not end it (decision 14). With the flag off it is off.
**The way back (decision 16):** while it is on and the curated generator runs, the Diet Plan screen shows one line above the plan with `TURN OFF`, for every tier: `New plans use foods you eat often.`, or, when the last 28 days show none that fit, `New plans will use foods you eat often once your log shows some.` TURN OFF records a "not now" for N4: off at once, the card may come back after its 14 days, and nothing stands in the list of stopped suggestions that the user never stopped. When the record is written it says `Turned off. The refresh arrow makes a plan without them.`; when it is not (signed out meanwhile), nothing changes and nothing is said.
The line is its own small widget. It watches the decision log, the restore tick, and what the next plan would be built for (`dietPlanRequestProvider`: the food type, the strategy and its carb target, by the screen's own function; the card watches the same), so an answer from another phone shows at once, and reads the usual foods when it builds. With a flag off it returns before it touches a provider. It never swaps the plan on screen. This is N4's revert: AS4a's `revert` does not cover N4.

## D4. The card (N4, PRO weekly check, 14 days)
Checked in this order, the cheap things first: the flag; `_mayAsk` (PRO, the logs are back); not on already; not held back by the last answer (the engine's own rule, made public for this); then, over the 28 days, at least 7 days with itemised meals (`medium` or better of the existing confidence); then the places. It watches the day of the week strip's today cell (not the week, which every workout rebuilds), what the next plan would be built for, and the decision log. The evidence ends yesterday, so today's meals change nothing.
**Places:** `usualPlaces(foodType, strategy, carbTarget, ids)`, in the generator: one walk over the strategy's slot templates, required roles only, first usual food in catalog order that fits. No draw. The rule of what fits (cap, no food twice, no shared key ingredient) moves out of `_sampleDay`'s closure into one small class that both use; the goldens hold it. A first fit can count one less than possible. It counts a place that the food type keeps for egg, meat or fish (`slotNeedsFor`) for any usual food that fits it, so a plan can hold fewer; the measured numbers above have that in them. The bar is 4 (of 11 Balanced, 8 Low carb, 7 Keto).
The strategy and the carb target come from the function the screen uses (`dietPlanRequestFor`), and pass `_normalised`, so the card never counts for a strategy the plan is not built for.
- Reason: `You often eat rice, dal and curd.` The first three usual foods that have a food in this user's pool, shown as `foodNameKey` gives them; one or two when there are no more (`rice`, `rice and dal`), each cut at 24 letters.
- Change: `Your next diet plans use foods you eat often, as far as your targets allow. A plan you saved stays as it is.`
- One button, `USE MY FOODS`, and NOT NOW: an ask, no gentle half.
- **The tap** records the accept, and only when that is written opens the Diet Plan with a NEW plan, whatever is saved, and says: `A new plan with foods you eat often. Save it to keep it.` (the card has said that a saved plan stays) So the effect is seen at once, and nothing is lost by looking.

## D5. The Diet Plan screen
- `_generateFreshPlan` passes the matched ids when it is on (one call, `usualFoodsForPlan(foodType, request)`: empty when it is not on; it never throws: nothing readable means none).
- **No stamp, no new load rule:** a saved plan loads exactly as today, the hints and the PDF are as today. A plan that is built fresh (no saved plan, the refresh arrow, another food type or strategy) uses them.
- `DietPlanScreen(fresh: true)` starts with the saved plan already "checked" (`_checkedSaved = widget.fresh`, read once), so its first plan is a new one. The route takes it as `/nutrition/diet-plan?new=<ms since epoch>`, and that text is the screen's key: a Diet Plan already open behind another tab is built anew too. The address can outlive the tap (a web reload, back and forward), so the route reads `new` only within 60 seconds of it: after that the address is the plain screen and the saved plan loads.
- As today for any plan not saved: a later change of the strategy or the Supplements switch looks for a matching saved plan first, and loads it.
On a phone that has just been restored the first plan can come before the log is back; the next one uses it.

## D6. For N3 and the coach
N3's card needs a plan that is built AND saved, so the empty dinner shows what to eat: AS4b-3 takes the build out of the screen; it calls the same `usualFoodsForPlan()`. The coach reads no diet plan and states nothing about it.

## Files
New: `usual_foods.dart` (the match), `usual_foods_for_plan.dart` (the state, the names and the ids), `learned_diet_plan_flag.dart`, `diet_plan_address.dart` and `diet_plan_route.dart` (the address, and the screen for it), `usual_foods_line.dart` (nutrition/widgets), tests. Changed: `diet_plan_generator.dart` (the input field), `curated_diet_plan_generator.dart`, `nutrition_history.dart` (the family entries, the class of what fits stays with the generator), `diet_plan_screen.dart` (796 of 800 lines; five more: the field, two imports, the argument, the line; one comment is shortened to pay for it, and `_generatePlan` and `_savePlan` stay as they are), `app_router.dart` (the route's builder), `diet_plan_provider.dart` (`dietPlanRequestProvider`), `proposal_engine.dart` (the held-back rule public), `proposals_provider.dart`, `proposal_cards.dart` (the accept), `proposal_copy.dart` (N4's name there still says "your own foods"), the dev panel's toggle.
Pins to move, each on purpose: `athlete_state_registry_test.dart:1116-1147` (who reads `favourites` and the confidence), `signed_out_provider_rebuild_behavioral_test.dart` (counts), the flag lists. `proposals_flag_off_identity_test.dart` needed no change.
Docs: SoT (a concept `usual_foods_in_diet_plan`, the generator's text), naming, functionality flow, ship-dark, athlete-state.md, nutrition and profile CLAUDE.md, the design's N4 row, OI-706.

## Tests (each mutated once)
Pure: each step of the match and their order, a family against none, the dropped words, `chapati`, the new patterns, each alone and with a second food, twelve of round 2's 13 wrong names (`Gobi 65` still reads as gobi, which is Aloo Gobi: accepted); every catalog food finds itself; the places at the bar, with a cap, with a shared ingredient, on Keto. Generator on the real food table: goldens unchanged with an empty set; a set with nothing in the pool the same; for each of the 30 measured pairs of a user and a strategy with 4 places or more on that strategy, over 10 seeds (45 seconds): share more than 1.1 times today's (lowest measured there 1.19), mean protein at most 0.06 of the target under today's (0.035), the lowest day's calories at most 0.06 under today's lowest and the highest at most 1.12 of the target, and the mean of the 30 ratios more than 2 (2.27, so a rule at half strength shows); caps and purity as T3 and T4 (a contract of its own; today's floors stay where they are, for plans without usual foods); the places of the 30 pairs as the log has them; a Keto-vegan request keeps the set; determinism. Real Hive and providers: the card at 6 and 7 days, 3 and 4 places, a food type that excludes the foods, not now, accept, stop, resume, free, signed out, each flag off; accept with a saved plan (a new one is shown, the saved one is still stored and loads at the next opening), the same with the Diet Plan open behind another tab, an accept that cannot be written, the address reloaded after a minute (the saved plan), save, turn off, build; an accept from another phone while the line is on screen.

## Limits, stated
It reads names, so it is as good as the names. A family is wide: who logs dal gets any of ten dals, who logs rice any of six rices; that is what the card says. Some names still fall into a family they only resemble (soy flour, condensed milk, cheese naan; almond, oat and soy milk, which read as almonds, oats and soya; peanut butter as peanuts; chole as any chana, the roasted one too; egg white as any egg dish): then the card's sentence names the family, and the plan may hold a food of it the user does not eat. The plan's first food fills the search when a meal is logged from a hint, so a plan can strengthen itself; that is accepted. After TURN OFF the card is the only way back, 14 days later at the earliest. A "not now" on a second phone that has not yet heard of the accept turns it off: the latest answer counts. How often a plan needs the Supplements shake was not measured. The tap opens a new plan as the refresh arrow does: a plan that is open behind another tab with changes not saved is replaced, without a question. Ghee or sweets count like any food, inside the same calories.

## Round 1 (two seats, on v1): needs-changes. A: 6 P1, 6 P2, 7 P3. B: 2 P1, 8 P2, 6 P3
Both: the match in the plan was not the match that was measured (`Chicken` gave one food), Low carb and Keto were not measured, `_normalised` drops a new field, the card could name foods the plan cannot hold. A: always taking the usual food breaks the targets on Low carb and Keto (now a chance per sample and a term in the score, measured on all three). B: hiding a saved plan contradicted the card and bought nothing (stamp, notices and load rule are gone); the name "own foods" was taken; the state was read and not watched (the line watches; the plan is never swapped); the order of the checks; the words. Not taken: a per-meal list (D1 says why); a heal after a restore (D5 says what happens).

## Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 1 P1, 8 P2, 11 P3
The P1: with a saved plan the accept showed nothing, and the way to see it was an unlabelled arrow. Now the tap opens a new plan. Folded too: matching by a word inside a longer name is gone (step 4 of v2), the fold's wrong names, the two texts of the line, TURN OFF as a "not now" (a "stop" put a false row in the Captain's Log), the watches written out, what fits in one place, the empty pool, a contract of its own for the tests, the numbers. Not taken: a check of the plan the user already has (the card speaks of the next plans only); the loop through the hints (named in "Limits"); one catalog-wide maximum match for the places (round 1 found it differs in 5% of sets and never at the bar).

## The confirming pass (the same seat, on v3): 0 P0, 0 P1, 5 P2, 8 P3, each a sentence a builder would have had to guess
All five are in the text above: how long the address opens a new plan, the test bounds with room and a mean, where the screen's lines go, the places of the fold's patterns, what the line follows. AS4a's plan must say that its `revert` leaves N4 alone (OI-706 carries it). With that the plan is converged.
