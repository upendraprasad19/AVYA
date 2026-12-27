---
branch: strict-tier-ci-first
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/strict-tier-ci-first-ed91a75fc-review.md
---

# Plan review: strict-tier-ci-first, PR A (the merge block)

Founder decision 2026-12-27 (chat): the strictest tier gets its full tests on GitHub before its review; the reviews stay
required. Plan `docs/plans/strict-tier-ci-first.md`. This branch lands PR A only (U1 + U2): a catastrophic change merges only
when its accepted code review and Hermes report cover the exact code. PR B (U3 to U7) gets its own review and record.
Execution mode inline, one worktree. `feat(process)`, no bug fix, so no diagnose-doc.

## Rounds (context-blind Sonnet; section 7 of the plan holds what each one changed)

- **1, `harden`:** no P0; wiring, existing tests, live workflow condition, forgotten push route.
- **2, `harden`:** no P0, one P1: the "sync of main" skip was decided by the commit subject.
- **3, `harden`:** the folds of round 2; two gaps in exceptions. Work split into PR A and PR B.
- **4, `harden`, PR A only:** safe alone; one P2, again in an exception.
- **5, `converged`, PR A only:** the exceptions replaced by one rule; no P0 to P2.

## Ground truth used

`git merge-tree --write-tree` reproduces all of the last 150 merges on `main`; of 40 hand-resolved `sot_registry.yaml` conflicts
since 2026-11-20 the sync resolver fully solves 2; the tier of every record file read with `blast_radius_from_diff.dart`; the
finished check run on five real merges (four strict: refused for the missing field; one account: not strict).

## Code review and deliberate breaks

- Code review: 12 findings (1 P0, 2 P2, 9 P3), none a false alarm: 10 answered with a change, 2 kept as stated limits (6 and 7).
  The P0: from a checkout of `main` an extra word after the branch reached `main` through `safe_push.sh`. The same seat attacked
  the fix with about 45 push calls and none moved `main`.
- 46 breaks on `ed91a75fc` (GitHub run 52111091093): 42 caught, 4 not. Two showed a redundant clause in `review_binding_lib.dart`
  that hid the folder check; it is gone and the folder break is caught. One got an assertion (the unreadable `develop`) and is
  caught. One is equivalent: without the bare name `develop` the full ref name still matches.
- 11 breaks for the review fixes on `d6d80a318` (GitHub run 52113995919): 8 caught, 2 not, 1 did not compile. Both misses were
  gaps in the fixture (no `origin/HEAD`, no file named `main`); with them filled each break reddens one test. The third,
  rewritten so that it compiles, reddens one test. All three run locally on 2026-12-27.
