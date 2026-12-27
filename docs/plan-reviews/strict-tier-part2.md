---
branch: strict-tier-part2
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/strict-tier-part2-7af79fe2a-review.md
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

## Code review, deliberate breaks, trial on GitHub

- Code review: 6 findings, all P3: 3 fixed, 2 stated, 1 false alarm. Each code fix taken out again reddens one test.
- 29 breaks: 24 on `7af79fe2a` (GitHub run 52126914355), 23 caught; `any-branch-prefix` survived because every wrong ref in the test
  was as short as the prefix, longer ones are in the test now and it reddens. The 5 in the workflow and the tier list ran in a copy on
  the VPS: 5 of 5 caught.
- PR 710's own push: `May the live tests run` said `not-strict` in 45 s and the live tests ran green.
- Trial PR 711 (one comment line in `verify-payment`, no reviews, closed without a merge): the commit was blocked until
  `reviewFirst` was answered; `land_pr.sh --ci-only` ended `ci-green` in 14 minutes with the sweeps; `Live integration tests` was skipped;
  `safe_pr_merge --dry-run` refused: live tests not green, no review record.
