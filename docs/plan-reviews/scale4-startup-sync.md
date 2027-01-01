---
branch: scale4-startup-sync
date: 2026-12-23
plan: docs/plans/scale4-startup-sync.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/dc3eb5b16-review.md
---

# Plan-review record: the start of the app (scale phase 4, step 4a-1)

- Round 1: one context-blind seat on v1 (a delta sync with cursors), needs changes: `created_at` often comes from the phone and is no cursor, and the reload is slow for its trips, not its rows. v2 dropped the cursor.
- Round 2: another seat on v2, needs changes; v3 is one read-only function that the existing Edge Function asks first. The same seat checked v3: three corrections, all taken (only with `week_rows`, no start-up failure without the anon key, the ended reload is remembered).
- Code review: two fresh seats on the built change. One decision of round 2 was reversed: a statement over its time limit goes to the reads, not to a 500 (ADR-0017).

Evidence: live request log of 2026-12-23 (restores of 12.8 to 48.1 s, 231 requests in one opening) and the same rows in one statement on live data: 418 ms as owner, 369 ms with row security.

This record covers step 4a-1. Steps 4a-2 and 4b are app changes with their own pull requests.
