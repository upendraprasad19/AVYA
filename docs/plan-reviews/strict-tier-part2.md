---
branch: strict-tier-part2
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: pending
---

# Plan review: strict-tier-part2 (catastrophic changes go to GitHub before their review)

Founder decision 2026-12-27 (chat): the strictest tier gets its full tests on GitHub before its review; the reviews stay
required. Plan `docs/plans/strict-tier-part2.md`; it rests on part 1 (PR 708), which blocks the merge. Execution mode inline, one
worktree. `feat(process)`, no bug fix, so no diagnose-doc.

## Rounds (context-blind Sonnet; section 7 of the plan holds what each one changed)

- **1, `harden`:** no way to `main`; one P1 (no Dart on the runner), three P2 (order for a strict migration, a pinned `if:`, no real
  try of the refused path).
- **2, `harden`, a second reviewer:** no way to `main`; three P2. The main one: a SECURITY DEFINER draft was not strict, so it could
  start a live run and nobody was asked whether it fixes a weakness.
- **3, the second reviewer on the folds:** one wording gap (the six globs), folded in the reviewer's own words. Mechanical.

## Ground truth used

The workflow, both gates, the binding check and the merge scripts read at 6609fee34; no open pull request holds a draft with
SECURITY DEFINER (626 and 709 hold a draft each); the shared `pre-commit.sh` is not changed, so no hook is reinstalled.
