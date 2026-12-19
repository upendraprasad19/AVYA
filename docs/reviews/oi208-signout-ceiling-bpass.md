---
reviewed_at: 2026-12-02T22:07:00+05:30
staged_against: 68272177 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only: seat 1 mechanism, seat 2 tests and process)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 15
verdict: accepted
verdict_note: no P0/P1; every finding folded into one fix round or answered in the diagnose doc; the founder was not asked to triage (standing permission 2026-12-01, programme step 9)
---

# Code Review (B-pass) - OI-526 piece C1, PR #399

Seat 1 (mechanism) found no P0 or P1 and six findings; seat 2 (tests and process) found no P0 or P1 and nine. Both re-derived the timelines against the code and the gotrue 2.27.1 sources. Dispositions below; the fold round re-ran new mutants and the whole targeted set.

## Seat 1

### Finding 1 - P2 - guard_without_its_mirror
- **file:line:** `lib/core/services/auth_session_epoch.dart` `isAuthOrUnbindSuperseded`
- **claim:** the auth/unbind decision lacked the live "a different user is authenticated" term that the clear decision has: gotrue sets `currentUser` synchronously and delivers the event one microtask later, so a stale continuation in that gap could end the new session.
- **status:** fixed. The decision takes `authUidNow` and gains `differentUserAuthenticated`; truth-table rows B1 and R4d, notifier test "the client already holds B but the epoch listener has not run"; mutant N01 red 3.

### Finding 2 - P3 - function_exception_swallow
- **claim:** `TeardownGate.capture` had one `try` for four reads, so a throwing uid read left the departing uid null although the owner was read, and the clear then skipped itself on a normal sign-out (fail closed).
- **status:** fixed. One `try` per read; the fallback to the owner is computed outside; test "capture falls back to the owner when the auth uid read throws"; mutant N04 red 2.

### Finding 3 - P3 - residual understated
- **claim:** a spurious same-user `signedIn` during a teardown skips ALL four steps (not only auth/unbind) and leaves the user signed in with no feedback until C2.
- **status:** answered in the diagnose doc (impact item 3 rewritten, with the list of events that emit `signedIn`); C2's `superseded` outcome reports it.

### Finding 4 - P3
- **claim:** a supersession landing between the boxes of one `clearAllData` leaves a half-cleared session of the same user.
- **status:** accepted and stated in the diagnose (impact item 4); no code change.

### Finding 5 - P3 - telemetry attribution
- **claim:** the new LOW events post under the user signed in NOW, with the departing user's 8-character prefix in the message.
- **status:** fixed. No uid in either message; test asserts neither prefix appears.

### Finding 6 - P3 - kill switch
- **claim:** `gateOff` was captured at the start while `_stepMayRun` re-read the cache: a mixed state if the cache refreshed mid-teardown; four extra microtask yields from the hook awaits.
- **status:** fixed (the switch is read ONCE, `TeardownGate.off`, for the callbacks and the pre-checks); the yields are stated ("all steps run, no parameters", not byte-identity).

## Seat 2

### Finding 7 - P2 - tests
- **claim:** the `authUidNow == departingUid` term of `sameUserBack` could be deleted with nothing reddening.
- **status:** fixed. Row B2 (departing B, owner A, epoch moved, auth B); mutant N08 red 2. The diagnose's first-pass claim "1 and 1" was corrected.

### Finding 8 - P2 - tests
- **claim:** the kill-switch notifier test asserted only the trace, which `_stepMayRun` writes regardless of whether callbacks were passed.
- **status:** fixed. The test seeds a shared-box row that only a callback-less `clearAllData` wipes; mutants N02 and N03 red 1 each.

### Finding 9 - P2 - registry
- **claim:** 13 bare `line_range: N` cites of `auth_provider.dart` and `supabase_service.dart` were not re-pointed.
- **status:** fixed (all 13 re-measured; the second pass shifted the cites touched by the fold round); parity gate passes.

### Finding 10 - P3 - diagnose accuracy
- **claim:** the mutation counts double-counted two survivors; "two survived" in the bug class contradicted "eight"; `ownerNow != null` was called equivalent although it is only redundant at the in-lock call site.
- **status:** fixed (35 reddened, 8 survived, 1 load error; `ownerNow != null` stated as not equivalent as a pure decision; the plan's "red first" wording corrected to say there was none).

### Finding 11 - P3
- **claim:** bug class 2.180 and its index row sat before 2.179.
- **status:** fixed (moved after 2.179; the gate still passes).

### Finding 12 - P3 - observability
- **claims:** (a) the `auth_signout_teardown_superseded` event was asserted nowhere; (b) no test read the generation DURING an in-flight open; (c) the wiring pin did not check which stream is listened to.
- **status:** fixed. Test 4 asserts four events and no uid; a test reads the counter inside the open; the pin requires `Supabase.instance.client.auth.onAuthStateChange` and `onError:`; mutants N06, N05, N07 red 1 each.

### Finding 13 - P3 - OI-566 list
- **claim:** the removal list omitted the new tests' `debugResetHardeningCacheForTests()` calls and the switch sentences in the registry concept, the nested row and the naming row; the plan still said `_stepMayRun` and the callback parameters go.
- **status:** fixed (board text and plan corrected: the gate stays, only its switch goes).

### Finding 14 - P3
- **claim:** `await debugTeardownStepHook?.call()` is `await null` in production (one microtask yield per step).
- **status:** stated (see finding 6).

### Finding 15 - P3 - process
- **claim:** the plan-review record and this review file did not exist yet; `--record` absorbed unrelated growth in the budget baseline.
- **status:** the record and this file are written in the fold commit; the budget growth is acknowledged (the re-record is the §5 trigger and the soft band warned before this batch).

## Checked and found fine (both seats)
Callback polarity at every call site and fail-open on a throw; the generation bumped only where a new owner is assigned; the six `clearAllData` callers (only the teardown passes the callback); no deadlock (the in-lock callback reads statics and takes no lock; the log call is `unawaited`); the attach is in its own try/catch after `_initialized = true`; the repointed existing tests are not loosened; the source-grep slices still hold (`_stepMayRun` sits after `/// OI-51`).

## Founder triage notes
None: standing permission of 2026-12-01 (programme step 9: merge each step once the required checks and reviews pass, short report after).

## Tuning entry
- **2026-12-02** - blast-radius platform - 15 findings; 0 false_alarm; tuning: a decision made of several OR-ed terms needs a row where ONLY each term decides, and two layers protecting one effect (a pre-check and an in-step callback) are checked by a presence pin that the step is the condition of its own `if`; a kill-switch test must assert an EFFECT only the no-callback path produces, never a trace the gate itself writes.
