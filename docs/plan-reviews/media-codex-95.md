---
branch: media-codex-95
date: 2026-12-02
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/media-codex-95-bpass.md
---

# Plan-review record - library v31 (95 Codex animations)

Keystone record for the 4.12 merge gate. Platform tier, so it carries a B-pass (`bpass:` is set to `accepted` only after the
B-pass file exists with a bare `verdict: accepted`). Not catastrophic, so no Hermes.
Plan: `docs/plans/2026-12-02-media-codex-95.md` (r3). Diagnose: `docs/diagnoses/2026-12-02-media-codex-95-b7c3e1.md`.

## Rounds
- **Round 1** (context-blind Sonnet): not converged, 4 x P1. Rule P4 blocked 8 of the 76 old rows; the scope script's C4 and C6 went
  red for five N rows; plate/sheet tests used Wall Sit and Surya Namaskar as exemplars of "no animation"; tests used E095 in `held`;
  the seed-test literal list was incomplete. All verified against the files and folded into the plan (r2 amendments R1 to R8).
- **Round 2** (context-blind Sonnet, on the post-round-1 plan): converged, no P0/P1. Its end-to-end trial on copies reproduced
  860 rows / 859 files / 218 entries / 370,757,110 B and the scope check "OK (C1 to C6)". Wording and doc scope folded (r3, T1 to T8).

## After the rounds
No design change. The build followed r3; the fixes the targeted run (486 tests) needed are in the diff.

## Live steps
- **Storage upload** (founder go, 2026-12-02, in chat): 95 objects, 56,762,848 bytes, then `--verify --only`; after CI is green and the B-pass is accepted.
- **Merge:** same go, after the upload is verified (the web build ships the library, so the objects must be live first).
- No cloud migration (the cloud tuples carry no media keys).
