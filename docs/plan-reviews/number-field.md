---
branch: number-field
blast_radius: account
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/number-field-bpass.md
---

# Plan review: number-field (3a-0, the shared number field and the water target fix)

The plan is `docs/plans/number-field-3a.md` (v5). The founder approved it in
chat on 2026-12-14 ("let's go with your recommendations"). It is executed
inline in one worktree per slice. This branch is **3a-0** (PR 518).

## Review rounds (context-blind Sonnet reviewers; every claim was checked against code and the Flutter 3.41.4 SDK)

- **Round 1:** 3 P1 and 10 P2/nit, all folded in.
- **Round 2:**
  - 3 P1:
    - imperial height is total inches;
    - an edit of a prefilled value over the limits was blocked, which led to
      the old-value limits;
    - the ghost-commit decision was missing, as were its red tests.
  - P2s: the select rule leans on the SDK; SAVE is disabled rather than given
    an error line.
- **Round 3:** 4 P1 (the water stepper is 3900, not 3750; among others) plus
  P2s, all folded in.
- **Round 4:** **3a-0 CONVERGED.**
- **Round 5:** 3a-1 converged; nits folded in.

## Ground truth checked

- `TextField.selectAllOnFocus` and `onTap` ordering in 3.41.4.
- The water floor and ceiling (`water_target_service.dart`).
- Every caller of `setUserOverride`.
- The SoT cites.

## B-pass

`docs/reviews/number-field-bpass.md` is accepted. It found three P2 test
holes; each is fixed and re-proven with the reviewer's own mutant.
