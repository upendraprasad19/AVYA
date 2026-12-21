---
branch: as2c-home-news
date: 2026-12-21
plan: docs/plans/athlete-state-as2c-home-news.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/351b5b118-review.md
---

# Plan-review record: AS2c, the Home card "new in your Captain's Log", platform by its documents, dark

It states what the seats reported. All read the code; none ran a test.

**Round 1 (two seats, on v1).** Both `needs-changes`, no P0, six P1 between them: an ignored card would return at every start; opening the log another way would not clear it; two writes could lose one another; the check after a restore could read old rows; Home's hooks would create providers with the flag off. Both also said "new" would be false after a reinstall. Folded into v2, which also dropped a shared-card extraction and a rule that touched another card.

**Round 2 (a fresh seat, on v2).** `needs-changes`, no P0, one P1: the slot stood where Home's lazy list may never build it. Seven P2, among them that "two or more entries known" is the wrong test for an old log, in both directions; the restore marker and a silent baseline replaced it. Folded into v3.

**Confirming pass 1 (the round 2 seat, on v3).** `needs-changes`: every round 2 finding closed, two new P2 (the marker does not cover food and weight rows; `opened` before the marker would destroy the baseline). v3.1 states the first as a limit and puts the marker in the one guard.

**Confirming pass 2 (the same seat, on v3.1).** No P0, P1 or P2. Its verdict line still said `needs-changes` for one P3: a sentence of D1 that was false for a user who never restarts the app. The sentence was corrected as it asked (v3.2); the seat did not read v3.2.

**Tier.** Platform by the classifier, from the documents the landing edits; the code is account. The card is behind `enable_captains_log`, default OFF. Nothing server-side changes and nothing is deployed.
