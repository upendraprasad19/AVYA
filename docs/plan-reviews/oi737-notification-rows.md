---
branch: oi737-notification-rows
date: 2026-12-24
plan: docs/plans/notification-rows.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/40bcddb48-review.md
---

# Plan-review record: OI-737, the notification rows tell the truth

**Round 1 (two seats, on v1, which also held the reminder card).** `needs-changes`; both asked to split it, and both found the workout line false after the flip of AS7. v2: the rows alone, words that hold before and after.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 0 P1, 1 P2, 6 P3, "no round 4 needed". v3: the provider serves none while signed out, "not finished yet", the hours by the minute, the range of a clock.

**Code review** (one seat): 0 P0, 0 P1, 0 P2, 5 P3; 3 fixed, 2 accepted with the reason. The chip of the wake-up time has a name for a screen reader now.
