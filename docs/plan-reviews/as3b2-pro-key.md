---
branch: as3b2-pro-key
date: 2026-12-22
plan: docs/plans/athlete-state-as3b2-pro-key.md
blast_radius: platform
tier: ship_dark_build
review_rounds: 1
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/05cde8ea7-review.md
---

# Plan-review record: AS3b-2, the PRO key of the weekly check and the list of stopped suggestions, dark

**Round 1 (one seat, on v1).** `needs-changes`: 0 P0, 1 P1, 3 P2, 4 P3; every claim about existing code held. All folded in v2 (the plan's last section).

**Tier.** `ship_dark_build`: what a user sees is behind `enable_proposals`, default OFF; `test/contracts/proposals_flag_off_identity_test.dart` proves OFF creates no provider and draws nothing. Outside the flag: one feature key in a list nothing in `lib/` reads, and one paywall case no caller reaches while OFF. The flip takes the full x2.

**Code review** (one seat, on 05cde8ea7): 0 P0, 0 P1, 0 P2, 7 P3, no wrong behaviour. Missing tests added; after a stop, one line now says where to turn it on again.
