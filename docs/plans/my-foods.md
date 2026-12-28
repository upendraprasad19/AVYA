# The Diet Plan shows which of its foods are the user's own (OI-783)

## 1. What was wrong
A tester accepted USE MY FOODS and wrote: "I didn't see much, or any, change in my diet plan" (2026-12-28). The accept was stored and a new plan opened. Measured with the app's own generator on that tester's log and targets (Low carb, 2,074 kcal, 140 g protein), 60 plans each, share of foods the tester often eats:

| | without | with the card | with this change |
|---|---|---|---|
| Breakfast | 47% | 92% | 93% |
| Mid-morning snack | 48% | 97% | 95% |
| Lunch | 8% | 47% | 46% |
| Evening snack | 38% | 79% | 80% |
| Dinner | 9% | 5% | 32% |
| Whole day | 23% | 52% | 59% |

(The shares of the last column count mixed vegetables as one of their foods; without the card the whole day is then 25%.) Protein 1.03 of the target on average and 0.95 on the worst day, against 1.04 and 0.92 without the card.

So the plan did change, but:
1. Nothing on the screen says which foods are theirs. Two plans with other foods look alike.
2. "Mix Veg" and "Mixed vegetables", logged on 10 of 15 days, match no food of the plan's list, although it has Mixed Sabzi and Mixed Veg Curry. The code review of the first version named it a plain miss.
3. The main dish of lunch and dinner is none of theirs: this tester logs eggs, curd and whey, and a plan holds one egg dish a day.

## 2. What changes
- **A star** after the name of every food of the plan that the user often eats, for a screen reader "You often eat this". **The line** above the meals counts them: "7 of the 12 foods in this plan are ones you eat often, marked with a star." A plan with none of them keeps the old words ("New plans use foods you eat often."). Only while the card is on, for a new plan and a saved one, and after a swap. TURN OFF takes the stars away at once; the plan stays.
- **Mixed vegetables** are a food family of the log (`kFoodFamilies`), last in the list: a name with a second food of the list keeps that one, and a dish made with them (soup, pakora, pulao, paratha …) has none. The Captain's Log and the history screen therefore show "Mix Veg" and "Mixed vegetables" as one food.
- **The shake:** who logs protein powder often sees a star at the shake of the plan too. It is no food the generator picks, so it stays out of the generator's list and of the card.

The generator is unchanged. Of the 18 made-up users of its tests only the one who logs mixed vegetables gets other plans (proven: without that name the recorded plans of all of them are the old ones); this user's foods now fill 10 instead of 8 places of a Balanced day and 8 instead of 7 of a Low carb day.

## 3. Measured and not done
- **A second egg dish a day** for who eats eggs often: the main dish of lunch is then theirs on 27 of 60 days, but 48 (Low carb) and 59 (Balanced) of 60 days hold two egg dishes, about four eggs. The American Heart Association's advisory of 2020 allows a healthy adult about one whole egg a day, so a plan should not ask for four.
- **The day's egg dish at lunch**, where this tester eats eggs, instead of at breakfast: the whole day stays at 59% (Low carb) or falls from 46 to 41% (Balanced), breakfast falls from 93 to 67%, protein from 1.03 to 0.98.
So the main dishes stay the plan's own choice; the star and the count say honestly how much is the user's.

## 4. Tests
`test/contracts/usual_foods_in_diet_plan_writer_to_reader_test.dart`: the stars are exactly the usual foods of the plan on the real screen, the count, a saved plan, TURN OFF, a plan without any, the shake for who logs whey and not for a vegan. `test/nutrition/usual_foods_test.dart`: ways to write mixed vegetables, dishes made with them, a second food.

## 5. What a user sees
Without the card: the plan as before. PRO, card accepted: stars and the count at once, also on a plan saved earlier. A user who turned PRO off keeps what is on, as before.

## 6. Execution, tier, way back
Inline, one worktree. Two plan reviews and a code review. Way back: a revert; nothing is stored, no server part.
