---
branch: as4a-burn-correction
date: 2026-12-23
plan: docs/plans/athlete-state-as4a1-daily-burn.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/25ad15fe3-review.md
---

# Plan-review record: AS4a-1, what the user burns, as a Captain's Log entry, dark

**Round 1 (two seats, on v1).** Code seat `changes needed`: 0 P0, 3 P1, 9 P2, 3 P3. Seat for the numbers and the health words `changes needed`: 0 P0, 4 P1, 5 P2, 3 P3. v2: the range is never narrower than a tenth either way; nobody under 18 or underweight sees the entry; the words say what the logs suggest and that it is no target; the first weeks are called rough.
**Round 2 (a fresh seat, on v2).** `changes needed`: 0 P0, 0 P1, 10 P2, 9 P3. v3 takes its smaller version: three windows instead of five, one reading a week, no comparison with the formula (it goes to AS4a-4).
**Round 3 (the same seat, on v3).** `changes needed`: 0 P0, 0 P1, 2 P2, 9 P3. v4: days logged by half are common, so the range spans both readings of a low day (right in 78% of the cases instead of 37% when one day in three is half logged); the app's calorie floor decides what is printed, not whether there is a number (it had hidden a third of small women with a desk job whose logs are right).
Confirming pass by that seat on v4: 0 P0, 0 P1, 1 P2, 6 P3, text and one more field in the record, folded in v5.
Ground truth: the rule run on 20 kinds of simulated users in Python, then the app's own code on nine of them in Dart; every hit rate within 4 points.
