---
branch: number-field-3c-2b
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/number-field-3c-2b-bpass.md
---

# Plan review: number-field-3c-2b (the finish dialog's duration)

The plan is `docs/plans/number-field-3c.md` v7. The founder approved it in chat on 2026-12-14 ("let's go with your recommendations"). 3c-0, 3c-1 and 3c-2a have merged (PRs 523, 525, 526). This branch is **3c-2b**, and 3c-2c and 2d follow.

## Review rounds (context-blind Sonnet reviewers, on the shared plan)

- **Rounds 1-2:** no clamp; COMPLETE disabled while the duration is invalid; the controllers belong to a private StatefulWidget and are disposed in its own `dispose`, never after the `showDialog` future.
- **Rounds 3-4:** the `ctx` order pin is kept with `final ctx = context;`; the boxes stay 56 dp so U-D5 holds; the 3-digit fit is measured with the real font, and the padding is lowered if it does not fit; the import comes through `wardroom.dart`.
- **Round 5:** 3c-2b CONVERGED. An empty box disabling COMPLETE, and a timer above 999 minutes saving as it is, are both stated as behaviour changes.
- **Round 6:** the other units only (`mechanical_only: true`).

## Ground truth checked

- The old save was `(int.tryParse(text) ?? elapsed).clamp(0, 999)` and `.clamp(0, 59)` (`finish_dialog.dart` on `main`).
- `completeWorkout` has one caller, the COMPLETE handler (grep).
- It writes `durationSec: state.elapsedSeconds` through `markCompleted` (`train_provider.dart`), and that write is unchanged.
- Three Fraunces digits at 22 px measure 40 px (read from the font file).
- CI was green on `8a7535a6c`. The B-pass fold commit runs CI again before the merge.
