---
branch: oi722-gradle-cache
date: 2026-12-25
plan: docs/plans/oi722-gradle-cache.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a2e568d0c-review.md
---

# Plan-review record: the app build on GitHub keeps the files of a new plugin (OI-722)

**Round 1** (v1 and its draft, one seat without context, read only): `needs-changes`, 0 P0, 0 P1, 2 P2 (the key did not see the Flutter version; the test held one of four older copies), 8 P3. Answered in the plan and the draft.
**Round 2** (v3, after the trial, another seat, read only): `converged`, 0 P0, 0 P1, 0 P2, 7 P3, answered in v4.
**The trial** ran on this pull request before round 2 (runs 51756856457 and 51757860809): from the old copy a build fetches 130 files, from the new one none.
**Ground truth.** Read on 2026-12-25 from GitHub: 66 builds, 4 red, all with status 429 on the same file; the stored copy's date and size; the code of setup-java v6 (its key, no restore keys) and of GitHub's cache library (what a copy is matched by).
