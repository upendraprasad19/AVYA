---
branch: photo-crop
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/photo-crop-bpass.md
---

# Plan review — photo-crop (2a: profile picture and banner crop on the web)

Plan `docs/plans/photo-crop.md` (v7). Founder approved the direction in chat on
2026-12-14 ("let's go with your recommendations"). Execution is inline in one
worktree, as two PRs in order. This branch is **2a**, the web crop fix (PR 517).
2b (the 3:4 progress-photo crop) follows on its own branch.

## Review rounds (context-blind Sonnet reviewers, each claim checked against code and SDK sources)

- **Round 1:** the crop resolves the ROOT navigator at crop time, never a
  caller's context. It also covered both test fakes and pins, the web page
  size, the absence of an iOS app, and the docs list.
- **Round 2:**
  - P1: the reader-list test.
  - P2s: the capture's pinned locals, a web pre-check for a missing Cropper.js,
    the SoT ranges, the two-PR split, integer sizes, and keeping today's Android
    presets and titles.
- **Round 3:** P1: the capture order. P2s: a testable pre-check seam and a pure
  result file.
- **Round 4:** P1: the Photos screen shows "Upload failed" on a cancel. This is
  a pre-existing bug, scheduled as 2b's own `fix(profile)`. P2s: a sealed setup
  and a silent `noRoot`.
- **Round 5:** **2a CONVERGED**. 2b had one P1, a new cancel seam.
- **Round 6:** 2b nits (test placement, seam statement), all folded.

## Ground truth checked

- `image_cropper_for_web` 7.0.0 requires `WebUiSettings` and `window.Cropper`.
- The vendored Cropper.js 1.6.2 matches the cdnjs SRI sha512 values.
- `rootNavigatorKey` is the one `NavigatorState` key in `lib/`.
- During CI, `ci_sweep_scope_test` caught an `app_router.dart` import. It was
  replaced by `lib/core/router/root_navigator_key.dart` and re-proven.

## B-pass

`docs/reviews/photo-crop-bpass.md`: accepted. The one P2 (the outcome mapping
was untested) was fixed as the pure `uploadOutcomeForCropSetup` and
mutation-proven.
