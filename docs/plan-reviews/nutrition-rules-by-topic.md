---
branch: nutrition-rules-by-topic
date: 2026-12-24
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/nutrition-rules-by-topic-bpass.md
---

# Plan-review record: the nutrition, AI coach and home rules load by topic

Plan: `docs/plans/shorter-feature-rules.md` (OI-742). Tier L (rule files), blast radius account. Execution mode: inline. Founder go 2026-12-24 (chat).

Two context-blind Sonnet rounds, each with CI green:
- Round 1, at ec60ff914: 4 P2, 7 P3; fixed, except one P2 that was wrong (`meals` loads the search tab through `widgets/log_food_modes/**`).
- Round 2, at a18c3a5d6: 0 P0, 0 P1, 0 P2, 5 P3; converged, fixed.

Ground truth:
- Every non-empty old line stands byte for byte in exactly one new file, except the three `updated:` dates and 15 lines in which a false name, a limit or a "below" that crossed files was corrected (list in the plan's review log).
- All 23 topics loaded in a real session, each by one of its code files (`InstructionsLoaded` log), at a18c3a5d6; since then only four literal `paths` entries were added.
- Median load per code file: nutrition 30 KB (was 78), AI coach 28 (was 67), home 14 (was 43).
- Break on the real tree after the code review pass: two concept names taken out of their index rows, red.
