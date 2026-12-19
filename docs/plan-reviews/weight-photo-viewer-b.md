---
branch: weight-photo-viewer-b
scope: weight photo timeline, slice 2b-i PR b (the photo viewer a gold ring opens + the photo bytes source)
date: 2026-12-06
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/c4ec62fa4-review.md
---

# Plan-review record: weight photo timeline, slice 2b-i PR b (account)

Plan `docs/plans/weight-photo-markers.md`; programme board `docs/plans/weight-photo-timeline.md`
(founder decisions D8, D9, D10, approved 2026-12-06). Tier M, execution inline. Not a bug fix (no
diagnose doc). No migration, no Edge Function, no server change, nothing written to disk on the
device.

## Scope

`PhotoTimelineViewer` (a progress photo with its date and weight, "k of n" inside the tapped
ring's photos, back / next through all photos, close), its pure rules, the
`ProgressPhotoBytesSource` seam with the in-memory implementation and its owner rule,
`ProgressPhotoRepository.downloadObject`, the viewer's copy, and the Home card's push. PR a of the
same unit (the rings, `feature` tier) merged as PR 448.

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- The unit was first planned together with the viewer's graph, stats and prediction and the
  on-device store (`docs/plans/weight-photo-viewer.md`): two rounds, both NOT converged (4 P1,
  then 2 P1). By root CLAUDE.md 4.12.1 it was split; this record covers the smaller plan.
- **Round 1 (`weight-photo-markers.md`): converged, no P0 / P1.** P2s folded into section 10:
  the refresh mark written in the same `putAll` as the index; refresh callers incl. app resume;
  capture-time order; the Home card as a mountable widget; the tap rule keeping the tooltip; one
  shared close helper; two PRs in one APK cycle.
- **Round 2 (the post-round-1 plan): converged, no P0 / P1.** Stale lines rewritten to agree with
  section 10; the marker rule owns its sort; the real-tap anchor pins the bottom reserved size;
  the single `putAll` pinned by source, presence only; per-PR tripwire counts (section 11).

Ground truth: both reviewers read the cited code and the fl_chart 1.2.0, storage_client 2.8.0
and Riverpod sources named in the plan; every claim in section 2 held or was corrected.

## Gate loop and CI

Whole-project `flutter analyze --no-fatal-infos`: no warning, no error. Pre-commit gate loop
green on both commits. Full suite from CI on the PR (`land_pr.sh 449 --ci-only`: `ci-green` on
`c4ec62fa4`, plan-generator sweeps out of scope for the diff) before the B-pass was dispatched,
and again on the fix commit before the merge.

## B-pass

`docs/reviews/c4ec62fa4-review.md`: 4 findings (1 P2, 3 P3), 0 false alarms, all fixed on the
branch (plan section 14). Mutations: 31 on the first commit, 9 on the fixes, each applied,
compiled and reddening at least one test.

## Not provable here

That a photo opens on a device: `download` relies on the bucket's own-folder read policy (made in
the dashboard, no repo history). It is on the founder's device check for this slice.
