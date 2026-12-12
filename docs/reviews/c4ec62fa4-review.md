---
reviewed_at: 2026-12-06T16:02:27+05:30
staged_against: c4ec62fa42c89e5be553e5e0b29c71d49b7a3567
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 4
verdict: accepted
verdict_note: no P0 / P1; the P2 and all three P3 fixed in the follow-up commit on the same branch, before the merge; nine mutations of the fixes, each red
---

# Code Review — c4ec62fa4 (weight photo timeline, slice 2b-i PR b; PR 449)

Fresh Sonnet reviewer, no conversation context, on `git diff origin/main...HEAD` after CI green on
`c4ec62fa4`. Read-only seat (no mutation); the author's own mutation runs are in
`docs/plans/weight-photo-markers.md` section 13.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/photo_timeline_viewer.dart `_closeOnce`
- **claim:** the close request was DROPPED when the viewer was not the current route, and nothing
  asked again: the token listener fires once per change and the empty-list path schedules one
  post-frame call. With another route on top at the moment of a sign-out the user came back to a
  blank viewer with no close button; on an A to B switch the viewer stayed open on B's photos
  with A's ring as its counter group. No bytes leaked (the source is cleared, the owner rule
  holds): a stuck screen and a wrong counter.
- **verification:** `grep -n "_closeOnce\|removeRoute" lib/features/profile/screens/photo_timeline_viewer.dart`
- **fix:** `_closeOnce` now takes the route off the navigator either way: `pop()` when it is
  current, `removeRoute(route)` from under whatever is on top otherwise; `_closing` alone makes a
  second reason a no-op. Tests "an account change while ANOTHER route is on top..." and "two
  reasons to close while another route is on top...".
- **status:** accepted, fixed

## Finding 2 — P3 — asserted_fixture_value
- **file:line:** test/profile/photo_timeline_viewer_test.dart "the account changes AND the list empties in one frame"
- **claim:** `pops == 1` stayed green with EITHER guard removed (`_closing` or `isCurrent`), so
  neither was pinned on its own.
- **verification:** mutate `if (_closing || !mounted) return;` to `if (!mounted) return;` and run the file.
- **fix:** after Finding 1 the only once-guard is `_closing`; the observer now counts `didRemove`
  too, and three mutants each redden a test: the not-current branch removed (2 red), `_closing`
  removed (1 red), always-pop (2 red: it pops the route on top).
- **status:** accepted, fixed

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** photo_timeline_viewer.dart (counter, RETRY); progress_photo_bytes.dart `_fetch`
- **claim:** (1) "k of n" counted the tapped ring's ids as they were at tap time, so a ring photo
  deleted while the viewer was open still counted. (2) Bytes that arrived but did not decode were
  already in the memory cache, so RETRY got the same bytes again and could never succeed.
- **verification:** `grep -n "liveIds\|evict" lib/features/profile/screens/photo_timeline_viewer.dart lib/features/profile/services/progress_photo_bytes.dart`
- **fix:** the counter's group is the tapped ring's ids that are still in the live list; the
  source interface gains `evict(path)` and RETRY calls it before invalidating. Tests "a ring photo
  deleted while the viewer is open is no longer counted", "evict forgets one photo...", the RETRY
  case asserts the evict.
- **status:** accepted, fixed

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** progress_photo_bytes.dart, the owner rule
- **claim:** `startsWith('<owner>/')` is lexical: `'<owner>/../<other>/x.jpg'`, a nested path and
  an empty owner with a path starting `/` all passed it. Not exploitable today (paths come from
  the user's own index rows and the bucket policy is own-folder); the comment overstated it.
- **verification:** `grep -n "progressPhotoPathIsOwners" -A6 lib/features/profile/services/progress_photo_bytes.dart`
- **fix:** `progressPhotoPathIsOwners`: a non-empty owner and exactly `'<owner>/<name>'` with a
  non-empty name holding no further `/` (the shape `capture` writes). Test "only an object
  directly inside the owner folder is the owner's".
- **status:** accepted, fixed

Also taken from the clean-lens notes: the photo has a screen-reader label
(`ProgressPhotoCopy.viewerPhotoLabel`). Stated, not changed: a download that outlives its 30 s
bound keeps running and its body is dropped (bandwidth only); zoom resets when the photo changes.

## Lenses that returned clean
Writer / reader (entry fields, the UTC day on both sides of the weigh-in match, `photoIds` order,
the two `_kTokenWatchSites` counts, no stale registry range: the files this diff inserts into are
cited whole-file or not at all); function_exception_swallow (no `functions.invoke`); blast radius
(`lib/core/copy/**` and the repository fall to `account`; treated so); secrets (none; the path is
never logged); unawaited (`_fetch` cannot throw, so the `whenComplete` future cannot carry an
error; the timed-out download's late error is absorbed; `listenManual` closes on dispose);
missing_input (`download` exists in storage_client 2.8.0, `Future<Uint8List>`); asserted fixture
values (every date, counter and index recomputed from the fixtures; each negative assertion has a
positive control in the same test).

## Founder triage notes
None needed: no finding asks for a product decision.

## Tuning entry
- **2026-12-06** - blast-radius account - 4 findings; 0 false_alarm; tuning: lens 6 gains the "dropped once-only request" sub-check (a guard that DROPS a close / cancel / cleanup request when a precondition is false needs the question "does this request ever come again?"; a listener that fires once per change does not), with its test shape: put another route on top, then raise the reason.
