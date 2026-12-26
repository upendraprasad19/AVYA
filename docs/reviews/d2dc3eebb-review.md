---
reviewed_at: 2026-12-06T20:21:38+05:30
staged_against: d2dc3eebbae36a112990a51567d956b2ea4c4b7e
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, unawaited_no_error_sink, binder_queue_concurrency, telemetry_privacy, test_honesty]
findings_count: 3
verdict: accepted
verdict_note: no P0 / P1 / P2; three P3, two fixed in the follow-up commit on the same branch (each mutated once, red), one recorded as an accepted bound. The reviewer ran the three named test files first (60 green) and three mutations of its own (two red, one green: finding 1)
---

# Code Review — d2dc3eebb (weight photo timeline, slice 1b PR 1, the wipe; PR 453)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps ran). A fresh, context-blind reviewer; five lenses; the named tests first.

## Finding 1 — P3 — test_honesty
- **file:line:** `lib/core/services/progress_photo_files/progress_photo_file_sweep.dart`, the root check in `sweepProgressPhotoFiles` (`typeSync(root.path, followLinks: false)`)
- **claim:** no test had the root itself as a link. With `followLinks: false` removed from that check, a linked root would be swept through to its target, which can be outside the cache; the reviewer's mutant stayed green (38 of 38).
- **verification:** the reviewer's mutation 3.
- **fix:** test "a root that is a LINK is never swept through to what it points at" in `test/contracts/progress_photo_file_sweep_test.dart`. The same mutation re-applied by the author: 1 red.
- **status:** fixed

## Finding 2 — P3 — binder_queue_concurrency
- **file:line:** `ProgressPhotoFileQueue.run`
- **claim:** a task that never completes (a plugin call or a recursive removal that hangs) would hold every later evaluation; a later sign-out would then never empty the files on that device.
- **verification:** by reading: `_tail.then` awaited the task with no bound.
- **fix:** `taskTimeout` (2 minutes by default, injectable): the chain abandons a task after it and runs the next. Test "a task that never finishes is abandoned after the bound". Mutation (the bound removed): 1 red.
- **status:** fixed

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** `lib/core/services/supabase_service.dart`, `_attachProgressPhotoFileSweep`
- **claim:** if the stored session cannot be decoded, supabase_flutter reports no session at the start and the attach evaluation empties the files, even if a session were recovered later. The reviewer could not construct a case where the first read fails and the recovery succeeds (both decode the same text).
- **verification:** supabase_flutter 2.17.1 `supabase_auth.dart` 100-130, gotrue 2.27.1 1237-1320.
- **fix:** none in code: cache loss only, already stated as accepted in the plan (section 8 item 9); the review's confirmation is noted in plan section 10.
- **status:** accepted

## Checked and clean
- From the installed gotrue 2.27.1 / supabase_flutter 2.17.1 source: `Supabase.initialize` sets the saved session (expired or not) before it returns; an expired session whose refresh fails offline keeps `currentUser`; every local session removal the app can reach is followed by `signedOut` with the session already null (`SignOutScope.others` is the one silent case and nothing in `lib/` uses it); the stream replays to a late subscriber and the binder never reads an event's payload.
- Error sinks: the queue's task, the stream's `onError`, both unawaited reports, the attach's own try / catch. Nothing reaches the zone or fails initialisation.
- Interleavings of the `_queued` flag: none loses a sign-out or removes a signed-in user's directory.
- Telemetry: no path, file name or user id in any report.
- The nine shifted registry cites of `supabase_service.dart` point at the same text as before; the three doc rows claim nothing the code does not do.
- The reviewer's own mutations: the UUID rule without its anchors (1 red), a link named U kept (1 red), the root check following links (0 red: finding 1).

## Not done by the reviewer
The full suite (CI on this head ran it green), a device run, the web beyond the `isWeb` return, a re-run of the author's 39 mutations.

## Founder triage notes
None needed: no P0 / P1 / P2.

## Tuning entry
- **2026-12-06** - blast-radius account - 3 findings; 0 false_alarm; tuning: none to the lenses. The five-lens brief with "run the named tests first" and "three mutations of your own, not in the author's list" produced a real gap (a guard on the ROOT that only entry-level tests covered): when a guard is applied at two levels (the container and its entries), mutate each level separately.
