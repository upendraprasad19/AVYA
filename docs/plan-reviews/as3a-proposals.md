---
branch: as3a-proposals
date: 2026-12-22
plan: docs/plans/athlete-state-as3a-proposals.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/68529c394-review.md
---

# Plan-review record: AS3a, the proposal engine and the card, platform by its documents, dark

It states what the seats reported. All read the code; none ran a test.

**Round 1 (two seats, on v1).** Both `needs-changes`, no P0; seat A 8 P1, seat B 2 P1. Main points: decisions held in a derived provider were lost on every rebuild; Home would hold the whole Captain's Log live for a fixture; the card could not say what Full and Gentle change; Full as the solid button leaned the user to the larger step (decision 20); the key and the decision order were undefined; fields with no reader; the wrong tests were named. v2 took a token-only notifier, no log watch, change sentences, equal buttons, an order and the right tests.

**Round 2 (a fresh seat, on v2).** `needs-changes`, one P1 (a change sentence cannot fit a button at 320 dp), eight P2 (order by day let a clock set back reorder and end a stop; the resume rule contradicted itself; the card still above the calendar; the sheet at 320 dp; Home's observer not buildable; wiring written twice; no test for the notifier; no variant on accept). v2.1 folded all.

**Confirming pass (the round 2 seat, on v2.1).** Converged; six P3 notes, folded in v2.2.

**Tier.** Platform by the documents it edits (`docs/blast_radius.yaml`); the code is account and feature. Behind `enable_proposals` (default OFF, also needs `enable_captains_log`), which must not flip before AS3b. Nothing stored, synced or deployed.

**B-pass.** A Sonnet seat on a702ef1a7 (0 P0/P1, 1 P2, 8 P3), fixed or stated in 68529c394; a delta pass by the same seat (1 P3, a test of `ProposalsFlag.stored`), fixed in the acceptance commit. Accepted by the author under the founder's delegation: `docs/reviews/68529c394-review.md`.
