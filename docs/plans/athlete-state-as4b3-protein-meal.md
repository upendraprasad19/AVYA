# AS4b-3: diet plans with enough protein at the short meal (N3), dark

Date: 2026-12-23 (v4, after review round 2 and its confirming pass; every number measured with the code of AS4b-2 plus D2). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS4b (N3), §4, decisions 12, 14, 16, 17. Written on AS4b-2 (`docs/plans/athlete-state-as4b2-usual-foods.md`), whose files it extends and whose way it follows: the branch is brought onto merged AS4b-2 before the build. Tier M at `account`. Execution mode: inline, one worktree, one PR. Two plan reviews, then a code review.
Flag: `enable_learned_diet_plan`, the same as N4 (default OFF; it also needs the proposals flag and the curated generator). No migration, no Edge Function, no sync file.

**What round 1 changed.** v1 made one special plan at the tap and forgot the meal afterwards: the refresh arrow, a new strategy or the next day lost it. v2 does what N4 does: the accept is the memory, every new plan follows it, a line on the Diet Plan screen says so and turns it off. The route parameter, the one-plan rule and the move of a screen function are gone.
**What round 2 changed.** The meal's own average is taken over the days it was eaten (condition 4), the card comes back when another meal is short (D1, the memory per meal), the log's detail line and the dev panel are in the list, and the words and places a builder had to guess are named.
As in AS4b-2 the mark of an accept is the decision log, not a saved plan (the design's row): a save would overwrite the user's own, which the app cannot bring back (decision 16).

## What exists (read 2026-12-23)
- `proteinShortFact(days)` (`nutrition_history_views.dart`): when the full days average under 90% of the protein target, the meal of the three with the fewest grams. `slotProteinAverages(days)`: each meal's average over ALL full days, so a meal never eaten is 0.
- The Captain's Log says it from the whole history (`captains_log_provider.dart`), its usual foods and logging days from the 28 days before today.
- A saved plan shows its foods on each empty meal, with their protein (`dietPlanProvider`, `PlannedSlot.protein`).
- The curated generator gives breakfast 25%, lunch 30% and dinner 25% of the day's protein in all three strategies, but judges the day, not the meal.
- AS4b-2: `lastAnswerTo`, `heldBack`, `newDietPlanAddress` (a new plan opens after the tap), `UsualFoodsLine` with TURN OFF.

## Measured (`athlete-state-as4b3-measure.*`; 20 seeds a cell; run 4: ten kinds of targets, three strategies, three meals, 1680 plans)
**A plan of today does not promise protein at one meal.** A vegetarian's dinner (2000 kcal, 110 g) has its share, 28 g, in 10 of 20 plans, a vegan's in 2 of 20. A term in the day's score for that one meal (D2) gives:

| Balanced, 20 plans | its share | today: lowest, mean, plans at the share | with the term | and usual foods on |
|---|---|---|---|---|
| veg 2000 kcal, 110 g, dinner | 28 g | 16, 27, 10 | 27, 31, 20 | 27, 32, 20 |
| veg 1500 kcal, 110 g, dinner | 28 g | 14, 21, 4 | 25, 27, 14 | 23, 27, 15 |
| vegan 1800 kcal, 110 g, dinner | 28 g | 19, 24, 2 | 26, 32, 19 | 28, 33, 20 |
| eggetarian 2000 kcal, 130 g, dinner | 33 g | 22, 32, 11 | 31, 35, 18 | 30, 34, 18 |
| non-veg 2000 kcal, 130 g, breakfast | 33 g | 19, 29, 6 | 33, 35, 20 | |

("Today" is run 1, the term run 2, with usual foods run 3; the counts below are run 4 against run 5. "At the share": at least 95% of it. A type without slot needs, veg and vegan, samples 120 days instead of 40 with the term.) The usual foods keep their part of the plan (at most 10 points of the share less). Over all cells the meal is at its share in 1394 of 1680 plans, against 928 today: Balanced 583 of 600 (371), Low carb 471 of 600 (323), Keto 340 of 480 (234). The day's protein is 0.016 of its target higher on average (the extra samples help); for one of the 84 cells its average is 0.03 lower and its worst day 0.10 lower.
**It is an aim, not a promise.** On Keto and Low carb and at few calories the meal can stay under its share. Plans whose meal has less than 60% of its share: Balanced 0 of 600 (today 18), Low carb 17 of 600 (84), Keto 17 of 480 (44). That is where D1's bar of 60% comes from.
Weight 2.0: with 1.0 the share is reached in 1301 plans and 47 stay under 60% of it, at the same protein for the day (within 0.003 on average).

## D1. The rule (PRO weekly check, 14 days)
The Captain's Log and the card judge the same days: the 28 before today, and today, which is never a full day but brings today's target. `recentDays(days, todayKey)` cuts them out of a judged list (pure, `nutrition_history_views.dart`): the log cuts its `history.days`; the card builds only those days from `loadHistoryInputs()`, as `weekOnTarget` builds its seven (`recentNutritionDays`, `nutrition_history_provider.dart`). Both take the first day from `kLoggingWindowDays`. So the log's protein entry changes from the whole history to these days, as its neighbours have them; it is dark, so nobody sees it change. Its detail line becomes `From the full days of food in the 28 days before today.` The Nutrition History screen keeps its own days: it speaks of the whole history.
`({String slot, double averageG})? shortMealToPlan(List<JudgedDay> days, {required int proteinTarget, required Map<String, double> savedProtein})` (`protein_meal.dart`, nutrition/services, pure) names a meal when
1. at least 7 of the days are full;
2. `proteinShortFact` names it;
3. it was eaten on at least half of the full days (`mealSlots`): nobody is asked to start a breakfast;
4. its average over the days it was eaten is at most 60% of its share of today's target (`curatedTemplateForSlot(slot).share` of the protein the Diet Plan screen builds with): then a new plan has more there in all but the few plans above. Over all days, a full-protein dinner eaten on 4 of 7 days would read as a short one;
5. the saved plan, if it shows that meal, has less than 90% of the share there: an old or short plan is no answer.
The candidate: the flag, `_mayAsk`, the day strip's today, `heldBack`, then the days, as N4 reads them: not at every meal, glass of water or weigh-in; then no card for the meal that is on already. It watches `dietPlanProvider` and the target. A throw hides this card only and is reported, as N4's.
**The memory is per meal, one at a time.** The key is `n3:<slot>`. `proteinMealOn(decisions)` is the meal of the latest accept, unless any later event of another kind (`not now`, `too much`, `stop`, `resume`) has that same key. So when breakfast is the short one months after dinner was accepted, its card comes, an accept replaces dinner, and a "not now" to it leaves dinner on.
N3 and N4 may stand side by side in the Captain's Log (Home shows one card, N3 first). Each accept opens a new plan, the second with both.

## D2. The plan
`DietPlanInputs.proteinMeal` (a slot key, default null). `_normalised` drops a slot no template has before anything else, and copies it where it rebuilds the inputs. With it the day's score gains `2.0 × max(0, share − protein of that meal) / max(1, share)`, the same guard as the other terms (a stored target of 0 would make every score NaN), and a type without slot needs samples 120 days, as with usual foods; with both, still 120. Null: byte-identical (the goldens). The legacy generator, also when it is the fallback, ignores it.
`proteinMealForPlan()` and `proteinMealOn` stand in `usual_foods_for_plan.dart` beside `usualFoodsForPlan` (never throws; only one of the three meals counts). The screen passes it at its one `DietPlanInputs`.

## D3. The card and the line
- Reason: `Over your full days, dinner gives you the least protein: about 12 g when you eat it.` (condition 4's average; reworded after the code review, which showed a breakfast of 17.5 g named the lowest beside a dinner of 12 g). While the plans aim for another meal the change says `... at dinner instead of breakfast ...`.
- Change: `Your next diet plans put more protein at dinner, as far as your targets and foods allow. A plan you saved stays as it is.` No number: see Measured.
- `PLAN MORE PROTEIN`, NOT NOW. The tap records, opens a new plan as N4's does, and says `A new plan that aims for more protein at dinner. Save it to keep it.`
- The Diet Plan screen: `New plans aim for more protein at dinner.` with TURN OFF, under the line of the usual foods (`ProteinMealLine` in the same file, both drawn by one row). TURN OFF is a "not now" with the key of the meal that is on, and says `Turned off. The refresh arrow makes a plan without it.` The card may come back after 14 days, as N4's; but where the user's last N3 answer is a `stop` (they stopped another meal's card), TURN OFF records a `stop` with its own key, so it does not undo that. Keys: `protein_meal_line`, `protein_meal_turn_off`; the shared row is `_PlanMemoryRow`.
- The name in the list of stopped suggestions stays `Protein at your short meal`.
No payload: the key says the meal. A key with another word counts as none.
The Captain's Log then has the fact and the card on one page: the fact says what is short, the card what to do; both name the same meal.

## D4. The way back
TURN OFF, and the saved plan was never touched. The coming `revert` of AS4a is for the burn correction; the design's AS4a list gets a line that N3 and N4 store nothing it could revert.

## Files
New: `protein_meal.dart`; `test/nutrition/protein_meal_test.dart`, `test/contracts/protein_meal_in_diet_plan_writer_to_reader_test.dart`. Changed: `nutrition_history_views.dart` (`recentDays`), `nutrition_history_provider.dart` (`recentNutritionDays`), `captains_log_provider.dart` and `captains_log_copy.dart` (the log's protein entry), `diet_plan_generator.dart` (one field), `curated_diet_plan_generator.dart` (the term), `usual_foods_for_plan.dart`, `diet_plan_screen.dart` (one input and one line of the list; AS4b-2 left it three lines), `usual_foods_line.dart`, `proposals_provider.dart`, `proposal_cards.dart` (`_openNewPlan` takes its words), `proposal_copy.dart`, `dev_panel_screen.dart` (the toggle refreshes this card too).
Tests that pin what this changes: `athlete_state_registry_test.dart` (the readers of `proteinShortFact`), `signed_out_provider_rebuild_behavioral_test.dart` (the new provider), the Captain's Log tests of the protein entry (`captains_log_test.dart:267` and `:530`, and those whose days are older than 28).
Docs: SoT (a concept `protein_meal_in_diet_plan`; the saved-plan and generation concepts), naming, functionality flow, ship-dark (the words and limits join `enable_learned_diet_plan`), athlete-state.md, nutrition and profile CLAUDE.md, the design's N3 row and AS4a list, OI-706.

## Tests (each mutated once)
Pure: 6 and 7 full days, day 28 and 29, today; a meal eaten on 3 and 4 of 7 days; one eaten on 4 of 7 at full protein (no card); a meal under 60% of its share on days that reach 90% of the target (no card); 60% of the share and a little more; a saved meal at 89% and 90%; no target, a target of 0; each of the three meals; a target raised today.
Generator, on the real food table: goldens with null; a fingerprint of the measured plans; how many of 20 plans reach the share, per measured row (a weight of 0 with the samples kept, and 1.0, must fail); a target of 0 still builds a curated plan; an unknown slot is byte-identical; Keto for a vegan and Low carb without a carb target (the paths that rebuild the inputs) keep the meal; both signals on.
Real Hive and providers: the card and its words; the log names the same meal; every answer; the memory: another meal's accept replaces it, its "not now" and its "stop" do not, TURN OFF after such a stop keeps the stop, a resume does not bring the memory back, an unknown key is none; a throw; how often the history is read; a free user, signed out, before the restore, the flag; the accept opens a new plan with the meal, the refresh arrow and a new strategy keep it, TURN OFF ends it; a saved plan with and without enough at that meal, and saving one takes the card away; both cards accepted one after the other.

## Limits, stated
A user who eats that meal rarely gets no card. The lowest meal is the one with the fewest grams, as the log says it, so a lunch further below its larger share, or a meal eaten less often that is smaller when it is eaten, is not named. The card's grams are over the days the meal was eaten, the History screen's bar over all full days. A target raised yesterday can bring the card: the plan with more protein is then the answer. The 90% of the day is judged against the target history's latest entry, the meal against the screen's target; after a target change they are the same number. The plan names foods; whether they are eaten is the user's.

## Reviews
**Round 1 (two seats, on v1): needs-changes.** A: 4 P1, 5 P2, 3 P3. B: 6 P1, 8 P2, 5 P3. Together: the plan forgot the meal after the first plan; the card promised grams the generator does not always reach; a skipped breakfast counted as a short one; an old or short saved plan hid the card; a target of 0 broke every score; the log and the card read different days.
**Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 0 P1, 5 P2, 9 P3**, and its **confirming pass on v3: 0 P0, 0 P1, 1 P2, 4 P3**, each a sentence a builder would have had to guess, folded in v4.
