---
branch: training-and-nutrition-rules
date: 2026-12-27
plan: docs/plans/training-and-nutrition-rules.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/e9a112118-review.md
---

# Plan-review record: water on a day of many steps (AS8a)

**Ground truth.** Read at 6d917f1fd: the water rule, its four providers and every caller of `waterOn`, the steps' one rule and its day map, the history's judge, the words under the bar, the coach's snapshot (no water target in it).

## Round 1 (2026-12-27, one context-blind seat on ab6f9d209; verdict needs-changes)

| # | Finding | Answer |
|---|---|---|
| 1 (P1) | 250 ml makes half-steps: "3.6 L" shown for a need of 3,650 ml | True. The first step is 300 ml: every part of a target is whole hundreds. A test over every weight, job, training day and step part. |
| 2 (P2) | At the ceiling of 5 litres the line says more than is added | True. `waterTodayProvider.stepsMl` is what the steps really add, and the line prints that. |
| 3 (P2) | The history reads today's steps from the box and the card from its provider; a past day's verdict can move | Today: true, the history now takes the card's number. Past days: it follows the stored count, as it follows a workout moved onto the day; said in the plan. |
| 4 (P2) | OI-776 is not on the board | It is on branch `steps-reconnect` (PR 699), which lands first. |
| 5 (P3) | Three breaks no test finds | The history's builds are counted now. The select only spares a recompute, so the plan says less. `stepsByDay` once a build: read above the closure, no test. |
| 6 (P3) | Wording in the plan; `grouped` over a million; typed steps do not exist; EDIT TARGET opens with the bonus in the number | All four corrected; tests for the second and the fourth. |

Breaks of the answers, on a copy: 250 again (4 red), the words above the ceiling (1), today from the box (1), the history built with every step (1), the edit sheet with the steps (1).

## Round 2 (2026-12-27, another context-blind seat on e9a112118; no P0 or P1)

| # | Finding | Answer |
|---|---|---|
| 1 (P2) | A past day can turn from met to missed when the phone tells more steps for it later | True. The mechanism is out: a past day is judged without its steps, so it can only turn from short to met, at midnight, and never back. |
| 2 (P3) | Three documents and a register entry say the opposite; "39 tests of three files"; OI-776 not here yet | Corrected; PR 699 lands first. |
| 3 (P3) | EDIT TARGET opens below the bar and does not say why | It says so now: "The 300 ml for today's steps are not in it." The rest-day tip opens for coming days and says a rest day's number. |
| 4 (P3) | Three breaks no test finds | The scan of past days is gone; tests for the sheet at the ceiling and for the count between two borders. |
| 5 (P3) | The line is left-aligned in the centred sheet | Centred there. |
| 6 (P3) | 300 ml at 10,000 steps is a band, not a rate; the part does not grow with the body | The plan says band. The same for everyone, as the 500 ml of a training day. |

The code review of the same commit (`docs/reviews/e9a112118-review.md`): six findings, one P2 (the rest day's sentence at the ceiling), all answered.

Breaks of the answers, on a copy, 57 tests of five files green without one: a past day with today's part (1 red), today in the history without its steps (1), the sheet not knowing the ceiling (1), the sheet silent (2), the line with an old count (1), a rest day always 500 ml less (2), a border at 0 when signed out (1).
