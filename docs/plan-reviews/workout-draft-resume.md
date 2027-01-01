---
branch: workout-draft-resume
scope: The unfinished workout - kept on the phone, RESUME and DISCARD, counted for the day it started; the missed-day check, the freeze and Monday's credit wait for it
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/workout-draft-resume-7af26aced-review.md
---

# Plan-review record: the unfinished workout

Spec `docs/superpowers/specs/2026-12-27-workout-draft-resume-design.md` (founder-approved 2026-12-27), plan
`docs/superpowers/plans/2026-12-27-workout-draft-resume.md`. Tier L (streak, sync gate). Context-blind rounds, each checking the plan
against the code and reading the text after the round before.

**Round 1:** P1 3, P2 7, P3 4. **Round 2:** P1 3, P2 4, P3 1. **Round 3** (narrow, on what round 2 changed): P1 2, P2 4; one P1 was
wrong (`build()` does watch the account). All others folded.

**Breaks (rule 21), on GitHub:** 28 (run 52107542665), four survived: the owner check, the older missed day, the closed hours, the set
times. Each got a test; looking at the first one found a real bug (a draft write the box refuses was thrown into the LOG tap). Those
four and two new ones: all caught (run 52110516715). After the code review 18 (run 52115613610): two survived, both in the observer
(return on the same day; no credit due), and got a test. The last run is named in the pull request.

**B-pass:** two seats and a third on the fixes, 11 findings, no P0 or P1, all fixed.

Not checked on a phone.
