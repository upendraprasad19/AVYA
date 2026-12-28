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
- **A star** after the name of every food of the plan that matches one the user often eats, for a screen reader "Matches a food you eat often": the match is the one the plans are made with, so who logs toor dal sees a star at Dal Tadka too. "Often" is the Captain's Log's favourite, 3 of the last 28 days. **The line** above the meals counts them: "New plans use foods you eat often: 7 of the 12 in this one, marked with a star." A plan with none of them keeps the old words ("New plans use foods you eat often."). Only while the card is on, for a new plan and a saved one, and after a swap. TURN OFF takes the stars away at once; the plan stays.
- **Mixed vegetables**, in any spelling, stand for Mixed Sabzi and Mixed Veg Curry: a name that holds nothing but the words for it (`_isMixedVegetables`, `usual_foods.dart`). The rule only adds foods: "mixed veg omelette" stays an egg dish, "veg curry" and "sabzi" match what they matched. The first version made it a food family with a list of exceptions; both reviewers found dishes the list did not know, and names that lost a match.

The generator's code is unchanged. Of the 18 made-up users of its tests only the one who logs mixed vegetables gets other plans (proven: without that name the recorded plans of all of them are the old ones); this user's foods now fill 10 instead of 8 places of a Balanced day and 8 instead of 7 of a Low carb day.

## 3. Measured and not done
- **A second egg dish a day** for who eats eggs often: the main dish of lunch is then theirs on 27 of 60 days, but 48 (Low carb) and 59 (Balanced) of 60 days hold two egg dishes, about four eggs. The American Heart Association's advisory of 2020 allows a healthy adult up to one whole egg a day as part of a healthy diet, with less for some, so a plan should not ask for four.
- **The day's egg dish at lunch**, where this tester eats eggs, instead of at breakfast: the whole day stays at 59% (Low carb) or, for the same user on Balanced, falls from 46 to 41%, breakfast falls from 93 to 67%, protein from 1.03 to 0.98.
- **A star at the protein shake** for who logs whey: built and taken out again. It is no food a plan is made of, a "whey protein bar" set it, "protein powder" did not, and it stood beside a line that spoke of none.

A saved plan made for another food type or strategy may hold a usual food without a star: the stars follow the foods the current one can use. A midnight while the screen is open counts at the next opening.

So the main dishes stay the plan's own choice; the star and the count say honestly how much is the user's.

## 4. Tests
`test/contracts/usual_foods_in_diet_plan_writer_to_reader_test.dart`: the stars are exactly the usual foods of the plan on the real screen, the count, a saved plan, TURN OFF, a plan without any, a long name at large text, the Low carb foods, a second visit. `test/nutrition/usual_foods_test.dart`: ways to write mixed vegetables, dishes made with them, a second food.

## 5. What a user sees
Without the card: the plan as before. The Captain's Log and the history are untouched. PRO, card accepted: stars and the count at once, also on a plan saved earlier. A user who turned PRO off keeps what is on, as before.

## 6. Execution, tier, way back
Inline, one worktree. Account tier. Two plan reviews and a code review. Way back: a revert; nothing is stored, no server part.
