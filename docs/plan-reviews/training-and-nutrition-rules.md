---
branch: training-and-nutrition-rules
date: 2026-12-27
plan: docs/plans/training-and-nutrition-rules.md
blast_radius: account
review_rounds: 1
ground_truth_verified: true
verdict: pending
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
