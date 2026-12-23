---
branch: scale4-one-reload
date: 2026-12-24
plan: docs/plans/scale4-startup-sync.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/44133f206-review.md
---

# Plan-review record: one full reload per app start (scale phase 4a-2)

- Rounds 1 and 2: the whole of phase 4 (record `scale4-startup-sync.md`). Round 2 asked that an ended reload is remembered and that a failed one starts no second fan-out.
- Round 3: a fresh seat on v4, which waits for the END of a reload that has begun (reloads take 12 to 90 s on live, so v3's 15 s in all would have doubled the reads exactly when the server is slow). Converged with ten changes, nine taken; the one not taken is in section 6 of the plan with its reason.
- Code review: one fresh seat, accepted with fixes.

Evidence: `client_errors` `restore_completed` rows of 2026-12-22 and 23, the request logs of the two openings of 2026-12-23 21:52 and 21:53 IST, and the memory lab (plan section 7).
