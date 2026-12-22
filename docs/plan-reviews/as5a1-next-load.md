---
branch: as5a1-next-load
date: 2026-12-22
plan: docs/plans/athlete-state-as5a1a-next-load-rule.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/93659d568-review.md
---

# Plan-review record: AS5a-1a, the next-weight rule becomes one pure function

It states what the seats reported.

**Round 1 (two seats, on the AS5a plan v1, where this was D1).** Both `needs-changes`. For this part: the parity oracle must be the whole old resolver over Hive rows, not the per-lift body; the parsed DateTime must be kept (a string day changes legacy rows); the decay switch must be named.

**Round 2 (two fresh seats, on v2).** Both `needs-changes`, 0 P0 and 0 P1 (A: 6 P2, 7 P3; B: 2 P2, 12 P3). Both asked to split the move from the screen change, so this landing is the move alone. For this part: the resolver keeps the raw date string per row; the missing row shapes of the parity sweep. The rest belongs to `docs/plans/athlete-state-as5a1b-learned-try.md` or to OI-730 (the plan's own weights do not grow for a user who does the prescribed reps), found while writing v2.

**Confirming pass (the same two seats, on the split plans).** This plan: converged, 0 P0 to P2, 3 P3 each, folded.

**Tier.** L: live plan-engine code with no switch and no intended change of output. Nothing server-side, nothing deployed.

**B-pass.** A Sonnet seat on `93659d568`: no difference between the old and the new resolver found; 0 P0 to P2, 6 P3 (two unpinned choices, one unreachable line, coverage limits, registry wording), fixed in the acceptance commit. Accepted by the author under the founder's delegation.
