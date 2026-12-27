---
branch: slower-pace-card
date: 2026-12-27
plan: docs/plans/slower-pace-card.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/809d860d3-review.md
---

# Plan-review record: a slower pace when the lifts fall (AS8b)

**Ground truth.** Read at 6d917f1fd: the lifts' progress rule and its reader, the forecast's trend, the calorie card with its rests and its accept, the assembly of the stored targets, the list of the cards with everyone who switches over it, the profile's pace and its writer in Edit Profile, the coach's one suggestion.

## Round 1 (2026-12-27, one context-blind seat on 9e1f03776; ten findings, no P0 or P1)

| # | Finding | Answer |
|---|---|---|
| 1 (P2) | The card does not come back at midnight when its rest ends | It watches the day before it asks for the rest. |
| 2 (P2) | When the lifts cannot be read, a card that asks for less food comes through | `fallenLiftsProvider` tells "no answer" from "no fall"; without an answer such a card is held back. |
| 3 (P2) | The note promises more strength, which the plan's own source does not show | The note says that the weight goes down more slowly, that sleep and protein matter, and that an injury or an illness can be the reason. |
| 4 (P2) | A pace changed by hand does not rest it | The target's history does: moved by 100 kcal or more in the last 28 days. |
| 5 (P3) | The owner's guard at the tap has no test | It has one: the account changes between the tap and the write. |
| 6 (P3) | Two outcomes of a tap are silent | A pace that is another one by now is said. A change that was stored is said and shown, also when its record did not follow. |
| 7 (P3) | Two cards that move the target can be tapped at once | One at a time; the older plan's line says that both can stand. |
| 8 (P3) | Who weighs in once a week never gets it | Said in the plan. |
| 9 (P3) | Five documents and a button test | Corrected; the button's label is in the test. |
| 10 (P3) | Older versions; the weight the numbers stand on | Said in the plan; a test for the weight. |

Breaks of the answers, on a copy, 47 tests of four files green without one, each red: the day not watched (1), no answer read as no fall (1), a failed read is an answer (1), less food while lifts fall (3), more food held back too (4), only N2 is held back (1), the hold does not follow the lifts (1), the card does not follow the lifts (1), no rest by hand (1), the weight alone rests it (1), 27 days (1), 29 days (1), the entry in force left out (1), on the weight of today (1), the owner not asked again (1), another pace is not said (1), two targets at once (1), blocked for good after one (4).

## Round 2 (2026-12-27, one context-blind seat on 809d860d3; six findings, no P0 or P1)

| # | Finding | Answer |
|---|---|---|
| 1 (P2) | No test holds the note | The test has it word for word. |
| 2 (P2) | The bar of a change by hand is held by no close test | It is 1 kcal a kilogram now, with a test on each side and one for why it lies there. |
| 3 (P2) | The switch of the body fat is held by a source test alone | Two tests, for the card and for the tap. |
| 4 (P3) | Four sentences of the documents are not what the code does | Corrected. |
| 5 (P3) | The rest by hand is blind with the history off, and at the least the app plans | Off: no card. At the least: said in the plan. |
| 6 (P3) | A break from training is not named | It is. |

Breaks of these answers and of those to the code review, on a copy, 53 tests of four files green without one, each red: one step only (1), straight to the slowest (2), any fast fall (1), 100 kcal for everybody (1), half the bar (2), twice the bar (2), only first against last (1), the history off is no history (1), the old note (1), silent without a record (1), body fat at the tap (1), body fat in the card (1).
