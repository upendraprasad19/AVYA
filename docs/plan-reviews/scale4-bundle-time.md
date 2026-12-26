---
branch: scale4-bundle-time
date: 2026-12-24
plan: docs/plans/scale4-startup-sync.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/029759494-review.md
---

# Plan-review record: the reload in one statement, second try (scale phase 4a-1)

- Rounds 1 and 2: the design of 4a-1 (record `scale4-startup-sync.md`): one statement with the caller's rights, the reads as the way back. It did not change; two time limits did.
- The new part, section 8 of the plan, was checked by the code review's seat together with the diff.

Evidence: two real openings on 2026-12-23 (57014 after 8 s, abort after 12 s) and four rounds of the memory lab (branch `scale4-memory-lab`, never merged), the last one with every version in every place equally often.
