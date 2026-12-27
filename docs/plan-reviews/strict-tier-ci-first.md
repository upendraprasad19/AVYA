---
branch: strict-tier-ci-first
blast_radius: platform
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: pending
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
