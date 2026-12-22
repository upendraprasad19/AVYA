---
branch: as2d3-sleep
date: 2026-12-22
plan: docs/plans/athlete-state-as2d3-sleep.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/86b94837f-review.md
---

# Plan-review record: AS2d3, a night synced while asleep gets its full hours (OI-695), account

It states what the seats reported. All read the code and the plugin's source; none ran a test.

**Round 1 (two seats, on v1, one plan for readiness, steps and sleep).** Both `needs-changes`, no P0. For sleep: the "fuller wins" check ran outside the write, so a shorter reading could land last (P1); naps, tonight's early sleep and two apps reporting one night made the sum too large; a missing yesterday; "once" undefined. v2 is a plan for sleep alone.

**Round 2 (a fresh seat, on v2).** `needs-changes`, no P0 or P1, two P2 (with IST intervals a phone in New York would lose the morning's sleep in the evening; where the owner is taken, and that it is null at the splash) and seven P3. v3 changed the rule: a sleep belongs whole to the day its middle falls in, on the phone's clock.

**Confirming pass (the same seat, on v3).** One P2 left (one sentence still named the row's IST day) and four P3, folded in v3.1, which the seat did not read.

**Tier.** Account by the classifier. No migration, no deploy, no server change.

**B-pass.** A Sonnet seat on 5b7b7e29e (no P0/P1, 2 P2, 4 P3), fixed or stated in 86b94837f; a delta pass by the same seat (2 P3, stale cites in diagnose 7b3e90), fixed in the acceptance commit. Accepted by the author under the founder's delegation: `docs/reviews/86b94837f-review.md`.
