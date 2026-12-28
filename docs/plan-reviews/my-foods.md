---
branch: my-foods
date: 2026-12-28
plan: docs/plans/my-foods.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/c4d2de7fa-review.md
---

# Plan-review record: the diet plan marks the user's own foods

**Ground truth.** Read-only on 2026-12-28: the accept of the card is stored (13:07 IST) and 28 days of food names of that account; the app's own generator run on them, 60 plans per case. Code at ca785b90c.

**Execution mode:** inline, one worktree.

## Round 1 (d471f9a76, all checks of GitHub green, sweeps included): needs-changes, 1 P1, 2 P2, 4 P3; the code review of the same head: 2 P2, 5 P3

| Finding | Answer |
|---|---|
| P1 and P2: the food family with a list of exceptions takes dishes it does not know; "mixed veg omelette" is no egg any more | Another design: no family. A name that holds only the words for mixed vegetables also matches Mixed Sabzi and Mixed Veg Curry. |
| P2 of both: "sabzi", "veg curry" lose a match, so plans change for others | Gone: the rule only adds. Tested by name. |
| P2 and P3: "You often eat this" is said of the whole family, and of 3 days in 28 | It says "Matches a food you eat often", what the plans really use; "often" is the Captain's Log's own rule. Both are in the plan. |
| P3: "mixed veggies", "veg mix", "mixed sabji" | Match now. |
| P3: the shake matches "whey", not "protein powder" | The documents say whey. |
| P3: whey alone was told that new plans use their foods | The words for "none yet" again. |
| P3 of both: "1 of the 1 foods"; the line no longer says what TURN OFF is about | "New plans use foods you eat often: 7 of the 12 in this one, marked with a star." |
| P3: stars of a plan saved for another strategy; midnight | Said in the plan (midnight only since round 2). |
| P3: no test of the row at large text, of the patterns | Added. |
| P3: tier, "generator unchanged", the health statement, the 46 to 41% | Corrected. |

## Round 2 (c4d2de7fa, all checks of GitHub green, sweeps included): no P0 or P1, 1 P2, 8 P3; the code review of the same head: 5 P3

| Finding | Answer |
|---|---|
| P2: the stars of a Low carb plan are not tested | Tested: the request's own foods, other than the Balanced ones. |
| P3, six of both: the shake's star (a whey bar sets it, protein powder does not, "none yet" beside a star, not tested on the screen) | The star at the shake is gone. `usual_foods_for_plan.dart` is as on main; what is marked is the set the generator gets. |
| P3: a second visit, "mixed veg rice" and "masala", one line and the star beside the name, the TURN OFF label | Tested. |
| P3: a food twice in a plan would count twice | Meant: the line counts rows, as the user sees stars. |
| P3: "1 of the 1 in this one" | Only for a plan of one food, which the app does not make. |
| P3: midnight, the older plan's lines, registry, line numbers | Corrected. |

Every finding has its answer in the code, a test or a document; none is open.
