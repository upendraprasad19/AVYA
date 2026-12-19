---
branch: number-field-3c-2a
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/number-field-3c-2a-bpass.md
---

# Plan review: number-field-3c-2a (the set row on the shared field)

The plan is `docs/plans/number-field-3c.md` v7. The founder approved it in chat on 2026-12-14 ("let's go with your recommendations"). 3c-0 merged as PR 523 and 3c-1 as PR 525; this branch is **3c-2a**, and 3c-2b..d follow.

## Review rounds (context-blind Sonnet reviewers, on the shared v7 plan)

- **Rounds 1-5:** the per-box limits (SEC 5 ints = up to 21600 s, MIN/KM 3.2, REPS 2.0, KG 4.2); refuse, never cut; Done on every box; `selectAllOnEveryTap` only for a faded box; the flag-OFF path must read decimal minutes and refuse the live bounds; the reps message must not blame the cloud.
- **Round 6:** a wording fix only (`mechanical_only: true`). Converged.

## Ground truth checked

- The old SEC box used a 4-digit `LengthLimitingTextInputFormatter`, which cut 10800 to 1080 (e5b1c8).
- The flag-OFF cardio branch read minutes with `int.tryParse`, so 12.5 failed (7e3d5b).
- Migrations 084/085 let the cloud accept reps up to 10000, so the old message was false (b8e4d2).
- CI was green on `4204ba9f7`. The B-pass fix commit runs CI again before the merge.
