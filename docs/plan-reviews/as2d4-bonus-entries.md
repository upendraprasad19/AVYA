---
branch: as2d4-bonus-entries
date: 2026-12-22
plan: docs/plans/athlete-state-as2d4-bonus-entries.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/02f06a7a1-review.md
---

# Plan-review record: AS2d4, usual sleep and usual steps in the Captain's Log, platform by its documents, dark

It states what the seats reported. All read the code; none ran a test.

**Round 1 (two seats, on v1: sleep, steps, readiness and measurements).** Both `needs-changes`, no P0, three P1: the registry test allows only named importers of the rule files; the steps window did not fit a marker that is a day behind (both seats, one as P1). Also: hiding an entry under its bar departs from decision 15; no rule for old data; measurements would be a third renderer with its own unit, age and chip rules; the coach reads a restored night as 0 hours. v2 dropped measurements, tied steps to the marker and gave the entries the states of the others. The coach defect was a live one and is fixed in the landing before (OI-726).

**Round 2 (a fresh seat, on v2).** `needs-changes`, no P0 or P1, five P2, among them: no rule for an absent, broken or future marker; two windows for steps; last night left out for a false reason; a quality chip under coloured counts reads as a verdict. v3 dropped readiness, which has its own card, and has one helper for both entries.

**Confirming pass (the round 2 seat, on v3).** One P2 (with the sync off the entry would say "not enough data yet" for good) and six P3, folded in v3.1. The seat called the plan converged with the P2 and one rounding rule fixed; it did not read v3.1.

**Founder.** That readiness and measurements are not entries departs from the examples of design §3's bonus row ("never required"); it was told to the founder on 2026-12-22. The bars and the words are on the list the flag's flip waits for (OQ-AS2).

**Tier.** Platform by the classifier, from the documents the landing edits; the code is account. Behind `enable_captains_log`, default OFF. Nothing server-side changes and nothing is deployed.

**B-pass.** A Sonnet seat on acb6761d1 (0 P0/P1, 1 P2: the steps marker vouched for restored counts, diagnose 3c8e1f; 4 P3), fixed in 02f06a7a1; a delta pass by the same seat (1 P3, the steps sentence), fixed in the acceptance commit. Accepted by the author under the founder's delegation: `docs/reviews/02f06a7a1-review.md`.
