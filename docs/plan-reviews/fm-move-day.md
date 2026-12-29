---
branch: fm-move-day
plan: docs/plans/2026-12-29-first-month-1d2-move-day.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8e9f54393-review.md
---

# Plan review: first month, Move day on the next-workout card

Two context-blind Sonnet reviewers.

Round 1: the card after a move can show another workout or none; two planned breaks could not fail; a
source two weeks ahead had no wording.

Round 2: the source could stop being a workout while the sheet was open; after midnight a tap could
rescue a missed day; the toast would call next week "this week"; two tests could not fail.

Breaks run on the built code: seven (rest filter, preview filter, allowance watch, button without a
target, busy guard, refusal line, source check), each turned a test red.
