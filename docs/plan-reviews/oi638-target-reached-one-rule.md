---
branch: oi638-target-reached-one-rule
scope: OI-638 unit 1, one rule for "target weight reached" in the app (chart footer, Weekly Report callout, Home card, date gate)
date: 2026-12-07
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/cf47edc61-review.md
---

# Plan-review record: OI-638 unit 1 (platform)

Plan `docs/plans/oi638-target-reached-one-rule.md` (precedence: section 9 over 8 over 1 to 7).
Founder decision 2026-12-07: "one rule: within 0.5 kg". Execution inline. Bug fix, diagnose
`7c2e9b`. App only: no migration, no Edge Function, nothing deployed. OI-638 stays open for the
two server push lines (unit 2).

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1: NOT converged** (3 P1): the Home screen never read the goal; the list of existing
  tests that state the old outcome was incomplete; the flat-series guard is unreachable with a
  real target. Folded as section 8 (which also aligned the date gate).
- **Round 2 (on the post-round-1 plan): NOT converged** (1 P1): one more widget test that
  changes; and a P2 that the chart's goal must be watched. Folded as section 9.
- **Round 3 (on the post-round-2 plan): converged**, no P0 / P1.

## Ground truth

Every round traced `projectionCalloutKind`, `goalReachedFor`, `canProjectGoalDate`, the chart
and their tests against the code. 15 mutations by the author (15 red), 12 by the B-pass
reviewer (12 red), one more for the B-pass fix (red). CI green on the reviewed head with the
plan-generator sweeps run.
