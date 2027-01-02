---
branch: as4a5-ask-to-log
date: 2026-12-24
plan: docs/plans/athlete-state-as4a5-ask-to-log.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8c62c608c-review.md
---

# Plan-review record: AS4a-5, the ask to log, dark

**Round 1 (one seat, on v1, which also held N1 and N5 from the weight alone).** `needs-changes`: 0 P0, 4 P1. Every P1 was on the two cards from the weight alone, or on a second rule for a weight that stands still. v2: N6 alone, on the forecast the app already shows.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 0 P1, 7 P2, 10 P3. v3: the rest after a calorie change stays in front of the ask, so the provider keeps its order; the two blocks are the 7 days that end yesterday, not calendar weeks; one bool is read from the history, so a meal builds nothing again; the card speaks of the number that keeps the weight level, never of what the user burns; the flip comes after `enable_one_forecast`.
**Mutants.** 22, one at a time in a copy; 20 reddened a test. One showed a second check that the first already makes (a burn that lacks something has a gap named, and only then): removed. One changes nothing that can be seen: reading the history once in place of watching it, because the burn watches it already and every good day changes both.

Lands on the branch `as4a4-burn-cards` together with AS4a-4 (one push, one CI run).

**Code review** (one seat for AS4a-4 and AS4a-5): 0 P0, 0 P1, 2 P2, 10 P3, every finding terminal. The rest in front of the ask was read with the code of the card that was due, so without one it did not hold: it now asks for N2's own 28 days.
