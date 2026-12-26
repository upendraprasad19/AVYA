---
branch: number-field-3c-1
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/number-field-3c-1-bpass.md
---

# Plan review: number-field-3c-1 (coach draft edit, coach fields, shared deletion rule)

The plan is `docs/plans/number-field-3c.md` v7. The founder approved it in chat on 2026-12-14 ("let's go with your recommendations"). This branch is **3c-1**; 3c-0 merged as PR 523, and 3c-2a..d follow.

## Review rounds (context-blind Sonnet reviewers)

- **Rounds 1-2:** the deletion rule must help only a malformed old text, and text-equal updates pass through; per-field save for the draft edit.
- **Round 3:** an error UI for the edit sheet; the compass test's `'abc'` changes to `'.'`; the reps width is not rule 25 (OI-604).
- **Round 4:** the walk-down test's seed is now `'-5'`; `kNumberUnreadableMessage` is a top-level const; a shape-valid deletion result must pass the normal rule.
- **Round 5:** the exact branch is `!shape || numberInputAccepts(old floor)`.
- **Round 6:** a wording fix only (`mechanical_only: true`). Converged.

## Ground truth checked

- `DraftSetInputFormatter` was used only by the two edit-sheet fields and its own test.
- `updateSet` (`ai_coach_provider.dart:2339`) is the only writer path, and the stored value is available at save time.
- Every case in `test/core/number_input_test.dart` still holds under the deletion rule.
- CI was green on `caac4515a`. The B-pass fix commit runs CI again before the merge.
