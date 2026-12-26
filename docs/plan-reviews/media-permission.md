---
branch: media-permission
date: 2026-12-16
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/media-permission-bpass.md
---

# Plan review — media-permission

Plan: `docs/plans/media-permission.md`.

Round 1 (changes needed, folded): the picker-cancel message told users to check a gallery permission; the
removal should be a `tools:node="remove"` marker so a library cannot add the permission back.

Round 2 (changes needed, folded): the test read only the main manifest, though flavor and build-type
manifests outrank it; the cancel pin had to assert the exact return; the privacy dialog listed a storage
permission; VISUAL_USER_SELECTED needed a removal too.
