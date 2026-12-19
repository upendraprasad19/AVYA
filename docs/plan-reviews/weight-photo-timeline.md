---
branch: weight-photo-timeline
scope: weight photo timeline, slice 1 (weekly photo check-in on the weight sheet + local photo index)
date: 2026-12-06
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d10e36af7-review.md
---

# Plan-review record: weight photo timeline, slice 1 (account)

Plan `docs/plans/weight-photo-checkin.md`; programme board `docs/plans/weight-photo-timeline.md`
(founder decisions D1-D18, approved 2026-12-06). Tier M, execution inline. Not a bug fix (no
diagnose doc). No migration, no Edge Function, no server change.

## Scope

A row on the Home weight sheet for the weekly progress-photo check-in (open / done; "add another"
only for a user with no weekly limit; no upsell wording), fed by a new local index of the user's
`progress_photos` rows in `userBox` that the Photos screen's capture and delete also write, a
provider over it, and an add flow that repeats the Photos screen's decisions. The server's free
weekly cap (migration 193) is untouched.

## Review arc (3 rounds, context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1 (plan revision 1): not converged, 6 P1.** Account-switch leak (no auth-token watch,
  no owner check on late writes); the cache owner stamp stored in a box sign-out clears and
  checked where Google sign-in never passes; the cache clear hooked to a function account-delete
  never calls; two tests that could not reach the writes they claimed to prove; an invented
  70.0 kg stamped on a photo for a user with no history; the sheet closed mid-upload swallowing
  the result. All folded into revision 2.
- **Round 2 (revision 2, the post-round-1 plan): not converged, 3 P1.** `flutter_cache_manager`
  3.4.1 `emptyCache()` leaves the files on disk (verified in the package source); the gallery
  cannot open offline at all, so the cache's stated benefit was false; the `'<anon>'` early
  return and the `_kTokenWatchSites` case were missing. Two rounds in a row with new material
  defects in the device cache: by root CLAUDE.md 4.12.1 the unit was SPLIT. The cache left this
  slice (board slice 1b, planned with the slice 2 viewer that reads it); revision 3 is the
  check-in alone, with the third P1 and the P2s folded in.
- **Round 3 (revision 3): converged, no P0 / P1.** Eleven P2 / P3 points, listed in the plan's
  section 11 with what the build took from each (one not taken: a refresh throttle).

## Ground truth

Every file:line in the plan's section 2 was confirmed by the reviewers at base 68fe0e2f4; the
claims the coordinator relied on were re-read directly (`clearAllData` clears `configBox`, the
callers of `releaseDeviceSessionIdentity`, the auth-token contract, the cache library's delete).

## Build deviations from the reviewed plan

In the plan's section 12: outcome messages are drawn inside the row while the sheet is open (a
snackbar sits behind a modal sheet; no round caught it), the index uses the raw `userBox` with an
explicit owner rule, one extra test seam. Nine mutations, each reddening at least one test.

## B-pass

`docs/reviews/d10e36af7-review.md`, on CI green: verdict accept, 9 findings (3 P2, 6 P3), every
actionable one fixed on the branch before the merge: a dev-panel writer for the kill switch, a
timeout on the index refresh read, the index writes serialised (a real race, reproduced by the
new test with the queue removed), the 400-row cap on captures, a refresh after `added`. Five more
mutations, each reddening at least one test.
