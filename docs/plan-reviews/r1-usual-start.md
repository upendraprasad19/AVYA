---
branch: r1-usual-start
date: 2026-12-24
plan: docs/plans/athlete-state-r1-usual-start.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: pending
---

# Plan-review record: R1, a card that offers the time they really start as the usual training time, dark

**Round 1 (two seats, on v1, which also held OI-737).** `needs-changes`; both asked to split it. A shown reminder minute would have been a second copy of the server's rule, which the founder ruled out for this card. v2: the training time alone.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 1 P1, 4 P2, 9 P3. "The workout reminder goes by it" is false for whoever trains up to half an hour after waking and in the first half hour of the day. v3: the card says that the reminder reads the time and promises nothing; the accept is a case of the switch AS4a-4 brought; the day of a stored session is the one it was finished on; what the provider watches is listed; the marker of the restored records is gone, because five starts on a new phone are five workouts done there.
**Mutants.** 35 on a copy (the rule, the walk, the provider, the accept, the clock words): 34 red at once; the distance over midnight in the provider had no test, got one, and is red.

Lands on the branch `as4a4-burn-cards` together with AS4a-4, AS4a-5 and OI-737 (one push, one CI run).
