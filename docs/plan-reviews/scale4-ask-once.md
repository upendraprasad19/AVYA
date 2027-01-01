---
branch: scale4-ask-once
date: 2026-12-24
plan: docs/plans/scale4-startup-sync.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a0564308d-review.md
---

# Plan-review record: ask the server once per app start (scale phase 4b)

- Rounds 1 and 2: the whole of phase 4 (record `scale4-startup-sync.md`), with 4b as reviewed there.
- v5 only takes away: the week rows (no such push in the opening of 2026-12-23), the daily fingerprints (risk of losing an edit against three small writes) and the invite summary (an existing rule). The rank rule became exact instead of timed: the server's record only grows.
- Code review: one fresh seat, accepted with fixes.

Evidence: the request log of the web opening of 2026-12-23 21:52 IST (`rank_promotions` read three times, `subscriptions` twice, `user_profile` seven times).
