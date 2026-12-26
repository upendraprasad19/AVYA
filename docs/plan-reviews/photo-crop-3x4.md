---
branch: photo-crop-3x4
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/photo-crop-3x4-bpass.md
---

# Plan review — photo-crop-3x4 (2b: the 3:4 progress-photo crop)

Plan `docs/plans/photo-crop.md` (v7), the same plan as 2a
(`docs/plan-reviews/photo-crop.md`). Founder approved the direction in chat on
2026-12-14 ("let's go with your recommendations"): a fixed 3:4 crop with
rotate. This branch is **2b** (PR 521).

## Review rounds (context-blind Sonnet reviewers; shared with 2a)

- Rounds 1-4: see the 2a record. Round 4 found the pre-existing "Upload
  failed" on a cancelled pick, shipped here as `fix(profile)` (diagnose
  `4c1e7b`).
- **Round 5:** 2b P1: a new cancel seam (`debugCaptureCancelled`).
- **Round 6:** 2b nits (test placement, seam statement), all folded.
  Converged.

## Ground truth checked

- `image_cropper` 12.2.1 (Android): `withAspectRatio(3, 4)` is applied after
  the preset block, so no preset is passed; `withMaxResultSize` caps only.
- `image_cropper_for_web` 7.0.0: JPEG for `compressFormat` jpg,
  `compressQuality` ignored, a cancel returns null.

## B-pass

`docs/reviews/photo-crop-3x4-bpass.md`: accepted. Two P2 (the plugin
arguments unpinned; a settings-build throw failed closed) and one nit (cache
residue) fixed and mutation-proven.
