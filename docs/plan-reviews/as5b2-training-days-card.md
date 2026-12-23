---
branch: as5b2-training-days-card
date: 2026-12-23
plan: docs/plans/athlete-state-as5b2-training-days.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a57c6f14c-review.md
---

# Plan-review record: AS5b-2 landing B, the training-days card and the move, dark

The plan covers both landings; its rounds are in `docs/plan-reviews/as5b2-training-days.md` (round 1: two seats, round 2: a fresh seat, then a confirming pass: 0 P0, 0 P1). This landing is D1, D2 and D4: the rule, the mover, the card and the words. `enable_proposals` is OFF.

**Changed while building.** The line about weeks that stay says "A week with another number of sessions stays as it is", because a session can also have been removed. A second run while one is on is turned away by the mover itself, also with the phase-advance lock switched off. The rule follows the calendar week, so an accept needs four invalidations and none of its own.

**Code review** (one seat, on a57c6f14c): 0 P0, 0 P1, 1 P2, 6 P3, all fixed with tests. The margin is asked of every week that moves, the card names the first week that differs, a template's day keeps its stamps, a stop given during the move stays. Added: the card waits for the restore of this run.
