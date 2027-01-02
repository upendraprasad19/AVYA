---
reviewed_at: 2026-12-22T21:00:57+05:30
staged_against: 6ee939f216f6cde348ad1bf6d242643ea2a7cda6
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [store_atomicity, single_flight_and_timeout, call_sites_and_restore_order, notifier_and_provider, flag_off_identity, clock_and_order, test_soundness, doc_drift]
findings_count: 9
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding terminal; the fix is CI-checked before the merge.
---

# Code Review (B-pass): AS3b-1, the decision log and its cloud copy (6ee939f21)

Whole diff 986721c9d..6ee939f21 read; migration 218 read as applied (immutable). Hive 2.2.3 source read for the "no await between read and put" claim. 12 mutants of mine run in the seat copy (two more than the brief allowed; see Seat notes).

**Verdict: SHIP-WITH-FIXES. No P0, no P1.** The store is atomic as claimed, the account guards hold at every await, flag OFF is silent. One P2 (the single flight is not single after its own 60 s limit) and eight P3.

## Finding 1: P2: single_flight: the 60 s limit abandons a pass without stopping it
`lib/core/services/sync/sync_proposals.dart:44-46`. `.timeout(_flightLimit, onTimeout: () {})` only stops WAITING; the abandoned `_proposalDecisionsPass` keeps awaiting its request and later writes. The loop then takes the next user or ends and sets `_flight = null`, so the next call starts a second pass beside the first.
- Two passes read `owed()` at about the same time: the same refusal is counted twice (`countRefusal`), so an event drops at the third pass, not the fifth.
- Order: the abandoned pass's request for event e1 can reach the server after the new pass sent e2; `created_at` is then e2 < e1, and a `stop` tapped after a `resume` sorts before it (the log's one order is server receipt).
- The abandoned pass is checked only by `gone()` (owner, generation); `SyncService.pausedForSimulation` is read at the call only.
- Also: a call for user B during user A's hung request waits up to 60 s (the loop is one at a time).
Mutant M1 (remove the `.timeout`) passes all 18 sync tests: the limit is untested. Needs a request that hangs more than 60 s then lands, so rare. Fix direction: let the pass check a "my flight is over" token after each await, or keep `_flight` set until the abandoned pass ends.
- **status:** fixed. The pass takes an `over` check that joins the owner check after every await, and the limit sets it, so a pass past 60 s never runs on beside the next one. Two tests with a short limit (a hung send, a hung refusal). The one request still in flight may land late, but its event is the first the next pass sends, so the order holds. A call for another user still waits up to 60 s behind a hung request: accepted, a card then only comes later.

## Finding 2: P3: test_gap: the sign-in restore call site has no behavioural test
`sync_service.dart:2299-2301`. The plan's "flag OFF: no request and no write from any of the four callers" and the flag-ON restore case are covered for three callers (`everyLeg`: pass, launch, weekly); the restore leg and the `checkAndSync` line are pinned only by a source-grep (`restore_completeness_test.dart`). Mutant M8 (drop `result.succeeded &&`, so a failed or cancelled restore also runs a pass) is killed by the grep pin alone; the 18 behavioural tests stay green.
- **status:** fixed. The restore is now driven for real: succeeded reads, flag OFF is silent, cancelled makes no pass (dropping `result.succeeded` reddens it). `checkAndSync` cannot run in the stub harness (`first_sweep_decision_test.dart` header); its line stays a source pin and its leg is tested by itself.

## Finding 3: P3: doc_drift: stale comment in proposals_flag.dart
`lib/features/profile/services/proposals_flag.dart:17-19`: "It must not flip before AS3b (the decision log) has merged: until then a decision lasts until the app is closed." Both halves are false now (AS3b-1 stores decisions; the ship-dark entry says the flip waits for AS3b-2). The diff updated the same sentence in the ship-dark file, both CLAUDE.md files and the functionality-flow line, and missed this one.
- **status:** fixed, the comment names AS3b-2.

## Finding 4: P3: refusal_class: SQLSTATE 23503 counts as a refusal of the event
`isDecisionRefusal` (`proposal_decision_store.dart:133`) takes every class 23 code. A foreign-key violation (23503: no `public.users` row for the id, e.g. an account being deleted or a users upsert that has not landed) says nothing about the event; five passes drop it. Rare (the row exists for any user who can tap a card), but "a missing table, a missing right or an outage says nothing about the event" is the rule the doc comment states.
- **status:** fixed, 23503 is not a refusal; the test's list moved with it.

## Finding 5: P3: ordering: web keeps milliseconds
`_serverAt` parses `created_at` with `DateTime.tryParse`; on web a 6-digit fraction is cut to milliseconds, so two server times in one ms tie there and fall to `seq`, `id`, while Android orders them by microsecond. Two devices must hit one millisecond; a stop and a resume of one device are separate requests, never in one ms. Note for the doc of `compareProposalEvents`, no fix needed.
- **status:** noted in the comment of `compareProposalEvents`.

## Finding 6: P3: mirror: the app counts bytes of Dart JSON, the table counts `jsonb` text of numeric values
`kProposalPayloadMaxBytes` assumes `jsonb` text is JSON plus spaces. A double such as 1e300 is 6 bytes in Dart JSON and 301 digits as `jsonb` numeric text, so a small payload can be refused by the check (23514) and dropped at the fifth refusal. No payload today (AS4a writes one `value` and one `before`); worth a numeric bound when AS4a lands. The other direction (the table refuses what Dart accepts) I could not find for id, code, key, kind, variant, accept_id, ist_day, seq, payload shape; Dart is stricter for uuid case, key length (UTF-16 units vs characters) and the surrogate rule.
- **status:** no change: no payload exists. AS4a writes the first one and bounds its two numbers (its plan's input).

## Finding 7: P3: launch_claim: "an ordinary launch sends nothing" is false in two states
`syncProposalDecisionsAtLaunch`: (a) a box with a newer `v` (after a downgrade): `pulled` can never become true (`_change` refuses), so every launch and every sweep reads the cloud; (b) a box that cannot be read: `pulled` is false and `owed()` is empty, same result. Both are stated limits in the plan for the card, not for the request count the scale programme counts. Also: any existing account with the flag ON makes ONE read at its first launch (documented in sync.md only as "the box has never read the cloud").
- **status:** fixed in sync.md.

## Finding 8: P3: untested guards
Mutants M2 (`ref.onDispose(() => sub?.cancel())` removed), M3 (listener without `_isMine`), M11 (cloud row with an unparseable `created_at` accepted: it is stored with a `server_at` that `_serverAt` reads as absent, so it is owed for ever and re-sent each pass) all pass every test. M2/M3 are guards against a leak and a write after an account switch that the box closing already prevents; M11 cannot happen with a real PostgREST answer.
- **status:** M11 fixed with a test. M2 and M3 are equivalent: after dispose `ref.mounted` is false, and after an account change the watched box is closed.

## Finding 9: P3: doc_drift: blast_radius declined reason for proposal_catalogue.dart
`test/contracts/blast_radius_sync_engine_platform_test.dart` (new entry) describes `proposal_catalogue.dart` as "the names of the proposals", and the file now also holds `raisable`, which decides whether a real card may show before the first pull. The declined tier stays right for the enum; a future edit of `raisable` would be classed with it.
- **status:** fixed, the reason names what the file decides.

## What I checked and found sound (not findings)
- C1: `_box.put` reaches `keystore.beginTransaction` (insert, visible to `get`) before its first await (hive 2.2.3 `box_impl.dart:82-86`; `userBox` is `GuardedBox.rawBox`, the raw `Box`, so no wrapper adds an await). A failed write cancels the transaction and re-exposes the old value; a change that read the optimistic value and wrote after it keeps it, harmlessly (the event is owed and sent). `_pending` is cleared per session generation, deduped by id in `ordered()`, and removed on a stored append, so a dropped event does not come back. A deleted cloud row leaves (the `select *` read does not filter `deleted_at`). Readers: every `as int` / `as Map` is behind `_readable`; `ordered`, `owed`, `pulled`, `changes` are wrapped.
- C2: the closure runs to its first await before `_flight` is assigned and always awaits at least once, so `finally` cannot clear a later flight. After every await the owner and generation are checked; `owed()` is read right after a check, so an event is never sent under another account. `_again` is per user, a pass for a user who is no longer current ends at once. Reports once; the retry controller already lists `sync_proposal_decisions`.
- C3: the new line in `restoreFromCloudForUser` runs after `_settleRestoreMarker`, outside the collector zone (the zone wraps the core only); `checkAndSync` line is after the session-changes call; weekly leg is inside `_safeRestoreOp` (45 s ceiling under the 60 s limit, so a hung pass shows up as a restore-op timeout in the sweep).
- C4: token is compared with the owner at build; the box watch dies with the box at an account switch; `decide` runs `add` and `append` synchronously to the put, so a tap cannot straddle a switch; no rebuild loop (`proposalsProvider` only reads).
- C5: flag OFF: no request, no write, no provider created; the only differences are one more completed future in the sweep's `Future.wait` and `restoreFromCloudForUser`. With events owed and the flag turned off and on again they wait; the sign-out that clears `configBox` also wipes the box.
- C6: the clamp only moves a confirmed event earlier; clock back brings a card back early (stated), clock ahead holds (tested).
- C8: apart from findings 3 and 9 I found no false statement in sync.md, database.md, athlete-state.md, naming, registry, ship-dark, both CLAUDE.md files or PROF-24; the design-line amendments and the retire-signal draft are claims about future work and about code outside this diff, which I did not re-derive.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16). Dispositions are on each finding. The author's mutants of the fixes: 8, 7 red; the eighth (the 60 s constant in place of the test's short limit) only makes the tests slower.

## Tuning entry
- **2026-12-22** - blast-radius platform - 9 findings; 0 false_alarm; tuning: for a single flight with a time limit, ask what the abandoned pass still does.

## Seat notes

Mutants (seat copy only, each restored; M1 to M12, two over the cap of 10):
- M1 remove `.timeout(...)` in `syncProposalDecisions`: sync test 18/18 green (SURVIVED, finding 1).
- M2 remove `ref.onDispose(() => sub?.cancel())`: behavioural 13/13 green (SURVIVED, finding 8).
- M3 listener `if (ref.mounted && _isMine)` to `if (ref.mounted)`: green (SURVIVED, finding 8).
- M4 remove `_again.clear()` in `finally`: green (SURVIVED; equivalent unless the loop throws).
- M5 remove `if (gone()) return;` after the upsert: 1 test red (killed).
- M6 `isDecisionRefusal` without `'400'`: 1 red. M7 without `'PGRST102'`: 1 red (both killed).
- M8 restore call without `result.succeeded &&`: `restore_completeness_test` 1 red, sync test green (killed by the source pin only, finding 2).
- M9 remove `_flight = null`: 13 red (killed).
- M10 `_unsendable` without the `i++` over a valid pair: 1 red (killed).
- M11 `_eventOfRow` without the `DateTime.tryParse(at)` check: green (SURVIVED, finding 8).
- M12 remove the weekly `sync_proposal_decisions` leg: 1 red in the sync test, 1 in `restore_completeness_test` (killed).
Each apply was confirmed by an exact one-occurrence match in the script; the unmodified store test ran green first (30/30).

Not done:
- The SQL rehearsal (`test/sql/user_proposal_decisions_local.sh`) and the migration pin test were read for what they claim, not run (docker is not allowed). The mirror of the checks of 218 was done by reading the file against `proposalEventRefusal`, in both directions.
- Not run: the provider widget tests (`proposal_cards_test.dart`) and the full set of pins I read in the diff (public api snapshot, noop trigger tables, retry controller, sync_telemetry count); CI was green.
- Not re-derived: the design-file amendments about AS5b/AS5c (decision 12, "weakMuscles stays at 84 days") and the numbers in the retire-signal draft (a simulation table I cannot reproduce here); `docs/plans/athlete-state-as3b1-decision-log.md` was read against the code, its Limits section agrees with what I found.
- The hung-request case of finding 1 was reasoned, not run (no test stub holds a request for 60 s here).
- `git diff` stat for `lib/` read in full; `sot_registry.yaml` line shifts (about 40 `sync_service.dart` ranges moved by 3 to 12 lines) were checked for direction only, not each one against the code.
