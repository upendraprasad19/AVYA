---
branch: as2-dead-insight-cards
date: 2026-12-21
plan: docs/plans/athlete-state-as2a-dead-insight-cards.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/da6078a1e-review.md
---

# Plan-review record: AS2a, the two dead insight cards (OI-304), platform

It states what the two seats reported. Both read the code; neither ran a test.

**Round 1 (one seat, on v1).** `needs-changes`, no P0, no P1; every fact confirmed at file:line. P2: the test's search needed an exact boundary rule, or it would match the live `ai_insight_card.dart` and `coach_deep_analysis_card.dart`. P3: class names in the search, all of `supabase/`, one more folder of historical records, owners of the flag and of OI-299, one line number. Folded into v2.

**Round 2 (a fresh seat, on v2).** `converged`, no P0 to P2; every round 1 answer confirmed, and the search pattern run over the tree hits exactly the places the plan changes. Three P3 notes folded into v3; a fourth is left to the code review.

**Tier.** The plan put the landing at account. The code review asked for one comment in `supabase/functions/_shared/streak_risk.ts` to be corrected, which lifts the branch to platform; no server behaviour changes and nothing is deployed.
