---
branch: r1-usual-start
date: 2026-12-24
plan: docs/plans/athlete-state-r1-usual-start.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/493a7a748-review.md
---

# Plan-review record: R1, a card that offers the time they really start as the usual training time, dark

**Round 1 (two seats, on v1, which also held OI-737).** `needs-changes`; both asked to split it. A shown reminder minute would have been a second copy of the server's rule, which the founder ruled out for this card. v2: the training time alone.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 1 P1, 4 P2, 9 P3. "The workout reminder goes by it" is false for whoever trains up to half an hour after waking and in the first half hour of the day. v3: the card says that the reminder reads the time and promises nothing; the accept is a case of the switch AS4a-4 brought; the day of a stored session is the one it was finished on; what the provider watches is listed; the marker of the restored records is gone: until they are back the card is missing, never wrong (the reason first given here, that a new phone has only its own workouts, was false; the code review found it).
**Mutants.** 35 on a copy (the rule, the walk, the provider, the accept, the clock words): 34 red at once; the distance over midnight in the provider had no test, got one, and is red.

Lands on the branch `as4a4-burn-cards` together with AS4a-4, AS4a-5 and OI-737 (one push, one CI run).

**Code review** (one seat): 0 P0, 0 P1, 3 P2, 6 P3; 8 fixed, 1 accepted with the reason. An accept writes a time of day or nothing.
