---
branch: food-amount-text
date: 2026-12-24
plan: docs/plans/food-amount-text.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/c950e1841-review.md
---

# Plan-review record: remember the amount of a food

- **Founder:** asked for the plan and for the build on 2026-12-24 ("yes, build both, meals by day first").
- **Round 1:** one context-blind seat on version 1: 0 P0, 1 P1, 5 P2. Taken: the scan drops the amount once any field of the food is corrected, a number as an amount no longer breaks the AI tab (diagnose 6b8e2d), broken characters are refused, the limits are worded exactly.
- **Round 2:** another seat on version 2: 0 P0, 0 P1, 8 P2, "converged after these corrections". Taken: the scan compares the texts of the fields and never parsed values, the order of the cleaning steps, tests that go red without each protection.
- **Added after round 2, for the code review:** a searched food in ml stores "250 ml".
- **Code review:** one fresh seat on c950e1841, CI green: 0 P0, 0 P1, 2 P2, 5 P3, all closed (one as OI-741).
- **Execution mode:** inline, one worktree, tests first.
- **Ground truth:** live data, read only, 2026-12-24: 511 of 534 stored foods are exactly 100 g, 510 of them with no number in the name. `nutrition_slot_put` (migration 181, `:166-206`, `:292`, `:307`) checks a fixed set of entry keys and stores `p_entries` as sent; the live `restore_bundle` returns whole rows of `nutrition_logs`.
- **No new switch:** a row without an amount stays byte-identical in Hive and in the push; the old path is `disable_nutrition_slot_sync`.
- **Not in this merge:** an amount for meals logged before, the legacy sync path, the unit of a barcode product. No migration, no Edge Function.
