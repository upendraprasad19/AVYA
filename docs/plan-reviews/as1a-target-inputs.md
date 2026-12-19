---
branch: as1a-target-inputs
date: 2026-12-19
plan: docs/plans/athlete-state-as1a.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/b68c860a4-review.md
---

# Plan-review record: AS1a, one caller of the calorie formula (OI-702)

- **Round 1:** needs-changes, 10 findings (cast order and thrown errors, thin matrix, one base, unpinned call-site gating, scope move, difference list). All folded into the plan.
- **Round 2:** needs-changes on v2, 4 P1 and 10 P2, none changing a user's number (orphaned `_declined` entry, a second env-switch list, non-finite numbers, late casts). All folded into v3.
- **Round 3 (this confirmation, context-blind, read-only):** every row of both review-log tables was traced to body text and checked against the code. Checked in the code: the `bmr_calculator.dart` `_declined` entry and that `user_repository.dart` is the only engine file importing it (the check reads direct imports only); both RECORD-switch lists (a third literal list in `regression_catalog_lib_test.dart` is not an equality list); the registry key regex accepting `behavioral_test_path_<suffix>`; the cast order of `recomputeDerivedTargets` and `resolveBaseMacroTargets` line by line; the seven callers and their `bodyFatCalcDisabled:` argument; the raw-read pin and dual-name test lines; the age-rule and consistency test lines; the 796 of 800 line limit; the stated outcomes of the late-cast and null-weight cells; M1 to M15 against the code. Commit 1 needs nothing that only commit 2 creates.
- **P2 left open:** (1) say how the recorder decides `"=a"` (compare the typed encoding, not `==`); (2) the local test-folder list omits folders that read the touched files (`test/sync`, `test/home`, `test/scripts`, others; CI covers them); (3) the fact line names `bmr.round()` for a NaN weight, but the throw is the earlier protein `.round()` (same category); (4) the T4a splitter should also track brackets and string literals.
- **B-pass:** a fresh seat reviewed `b68c860a4` (the refactor is equivalent; 2 P2 and 3 P3 on guard strength and line cites); all five were fixed in `a85379a71`. A delta round by another fresh seat re-ran the five contract files green, found the fix commit's `lib/` and `scripts/` hunks comment-only, re-mapped all 34 registry line cites of the six edited files to the branch's diff, and tried new mutants against each fix: each reported mutant is now red, and three residual P3 notes on guard strength remain (a bare `profile` pass-through, the argument-count floor, the counter placed before the comparison). Verdict accepted; record `docs/reviews/b68c860a4-review.md`.
