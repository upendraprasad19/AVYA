# AS3b-1: the decision log and its cloud copy (plan v3.2, converged)

Design `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §4 and §5 (AS3b, items 1 to 9). Branch and worktree `as3b-decision-log`, base `986721c9d`. Tier L (schema, sync); blast radius platform. Execution mode: inline. Dark behind `enable_proposals` (AS3a, default OFF). Order given by the founder 2026-12-22: before the scale programme's Phase 2. One migration, which needs its own founder go.

**AS3b is two landings.** 3b-1 (this): what the user did with a card is stored, synced and restored. 3b-2: the PRO key of the weekly check and the list where a stopped card is turned back on (no sync file, no migration).

## Facts (read at `986721c9d`)

- F1. `proposalDecisionsProvider` (`lib/features/profile/providers/proposal_decisions_provider.dart`) holds the decisions in memory; `decide()` is the one writer, called by `proposal_cards.dart`; `proposalsProvider` is the one reader, through the pure `openProposals`, which sorts by `seq`.
- F2. The only proposal today is the debug `fixture`. No accept writes a value yet.
- F3. The closest precedent is `user_session_changes` (PR 586, migration 216): table, draft rule, docker rehearsal, one restore op at launch. The push of a history row goes through `SyncSkipIndex` or is named in `kSyncWriteAllowlist` (`scripts/sync_hash_skip_atomicity_lib.dart:36`).
- F4. `checkAndSync` runs once at a cold launch; `weeklyFullSync` is the daily sweep, which `SyncRetryController` re-runs after an outage-shaped failure of a push op (`sync_` is one of its prefixes). A sign-in runs `restoreFromCloudForUser` and not `checkAndSync`.
- F5. A client write to a table absent from `backups/live_schema_columns.json` fails a gate, so the client half is committed after the live apply.
- F6. Founder rule (their message of 2026-12-21, item 3; not in the repo) for a new synced table: `updated_at` kept by a trigger, `deleted_at`, an index on `(user_id, updated_at)`.

## D1. One event

An event is one tap, never edited: `id` (uuid v4), `code`, `key`, `kind` (`accepted`, `not_now`, `too_much`, `stop`, `resume`, `revert`, `outcome`), `variant` (`full`, `gentle`, on an accept), `day` (IST), `seq`, `accept_id` (the accept an outcome or a revert belongs to) and `payload` (a map; empty today). `ProposalDecision` gains `id` and `payload`, and `decide()` an optional `payload`.

The nine points the design wants settled:

1. **Values.** An accept's payload holds `value` (the absolute result) and `before`. Applying SETS `value`; no step is ever added, so applying twice is applying once. For a diet plan (N3, N4) `value` names the plan by id, never holds it (payload limit 4 KB).
2. **Key.** The rule builds it from the code, its subject (T3 a muscle, T4 a lift) and its evidence window; the first real rule fixes the text in its own plan. The log stores it as given. The engine holds back per CODE: a stop on T4 stops every lift, until AS5c decides otherwise.
3. **Order.** Events the server holds, by its `created_at`, then `seq`, then `id`; then the events only this device holds, by `seq`, then `id`. `seq` is one more than the highest the device has seen, over all codes (the design said per key; one counter orders every key), and stays under the column's 2^31 whatever a cloud row holds. No device clock takes part in the order. The return day does use a day: for a confirmed event it is the EARLIER of the event's own day and the IST day of `created_at`, so a clock set ahead cannot cancel a decline. A clock set back brings a card back early, never late (the AS3a rule).
4. **Sending.** The id is the key; a duplicate is ignored; the table has no update for a client.
5. **Outcome.** Its id is uuid v5 of the name `outcome` in the namespace of the accept's id, so two devices write one row; the first to arrive wins, and a unique index in the table says the same. Written on or after day 28 by AS4a, which measures it. A `revert` (founder decision 16: a nutrition change can be taken back) is its own event, written by AS4a too, which also settles how often one accept can be taken back. The table knows both kinds now, so AS4a needs no second migration. Until then no code makes one, and the store never turns one into a `ProposalDecision`.
6. **Log against marker.** Already at the proposed value: the card is moot, not raised. Marker different or missing after a logged accept: the accept keeps its 14 or 28 days, nothing is re-applied silently, then the card may be raised again if the evidence still holds (the user may have changed it on purpose). One exception, for a marker that lives only on the device (T1): MISSING there means a reinstall, so the accept holds nothing back. Rows whose marker is the log itself (N6, T3, T4): the last accept or stop decides. The code lands with the first row that needs it: "moot" in AS4a, the exception in AS5b.
7. **Accounts.** D2 to D4.
8. **The PRO key does not join `_highValueFeatures`:** a device card has no server cost (3b-2).
9. **A goal or target change** between an accept and its outcome makes the outcome `void` (payload `result: void`, written on or after day 28 like any other), never a re-based number (AS4a, from the goal-change stamp). A profile push that is lost for good leaves N1 or N2 accepted but not in force; its card can return after its 28 days.

The design's "catalogue version" is not stored: nothing defines or reads one, and the code names the rule. The design line is amended.

## D2. The store

`lib/features/profile/services/proposal_decision_store.dart`: `userBox['proposal_decisions'] = {'v': 1, 'pulled': bool, 'events': [...]}`. The user's own box: a sign-out takes it away.

- Writers `append`, `mergeCloudRows`, `countRefusal`: each reads the box, checks the owner and puts with no await in between (Hive 2.2.3 shows a put at once, so two calls cannot lose each other's change; the queue of v3 protected nothing, no mutant could tell, and it went at the build), and refuses a value of a newer `v`. None throws; a failure is recorded.
- `append` refuses what the table would refuse (the checks of D3, mirrored in one pure function; one test reads both lists; also U+0000 and a lone surrogate, which `jsonb` and `text` refuse; the payload at 2,000 bytes of Dart JSON, because `jsonb` text adds spaces), and the `fixture` code (debug only, in memory as today). An id the store holds is not added again.
- An event carries `server_at` (the server's text, compared as an instant, then `seq`, then `id`) once the cloud confirmed it. Without it the event is owed. That is the whole outbox.
- `mergeCloudRows`: a row of another user is ignored; an unknown id is added; a known id takes the cloud's content (they differ only for an outcome two devices wrote); a row with `deleted_at` leaves the store.
- `isDecisionRefusal`, in the same file, is the classifier. `countRefusal`: the fifth refusal of THIS event (SQLSTATE class 22 or 23, PGRST102, HTTP 400) drops the event and logs `proposal_decision_dropped` once, as the coach card outbox does. An event the server will never take must not decide on one device for good. A missing table, a missing right or a gateway page is about the server and never counts.
- `pulled` becomes true with the first merge of a completed read.
- An event of an unknown code or kind (a later build, read from the cloud) is kept and not shown to the engine.

**The notifier.** State = the store's events plus `pending`, the decisions not yet in the box, joined by id and ordered as D1.3 (with `seq` replaced by the place, so `openProposals` does not change). `build()` returns empty on the `<anon>` token, reads the store in a try, and listens to that one key of the box (cancelled on dispose). `decide()` stays synchronous: it takes the next `seq`, adds to `pending`, and the append and then the sync follow; an entry leaves `pending` when the box holds its id. `pending` and the last `seq` live in the store object, per owner and session generation, so a rebuild of the notifier keeps them and a sign-out and sign-in (also of the same user) starts empty; a reset seam for tests. A failed write, the fixture and a second quick tap survive a box event for this run.

**No card before the first pull.** `proposalsProvider` offers a real code only once `pulled` is true for this user: on a new phone the declined cards must not flash up before their decisions arrive. A pure function `raisable(candidates, pulled)`; the fixture is exempt. `proposalsProvider` reads `pulled` from the store after it watched the decisions. Every box event sets a NEW list as the notifier's state, so the first pull of an empty cloud also recomputes `proposalsProvider` (its own test).

## D3. The table

`supabase/migrations/218_user_proposal_decisions.sql`, applied 2026-12-22 18:16 IST after the founder's go (reviewed as a draft under `test/sql/`). `public.user_proposal_decisions`, one row per event, PRIMARY KEY `(user_id, id)`:
`user_id uuid` (FK `public.users` ON DELETE CASCADE), `id uuid`, `code text`, `proposal_key text`, `kind text`, `variant text null`, `ist_day date`, `seq integer`, `accept_id uuid null`, `payload jsonb default '{}'`, `created_at`, `updated_at` (server `now()`, never sent by the client), `deleted_at null`.

- One outcome per accept: a unique index on `(user_id, accept_id)` where the kind is `outcome`.
- Checks: `code` is a short lower-case name and not `fixture` (no list, so a new code needs no migration); `kind` is one of the seven; `variant` present exactly on `accepted`; `accept_id` present exactly on `outcome` and `revert`; `seq >= 1`; key 1 to 200 characters; payload an object of at most 4,096 bytes.
- `private.user_proposal_decisions_touch()` (new, SECURITY INVOKER, the body of migration 192's) and the index `(user_id, updated_at)`: F6. A client cannot update a row, so today both serve only an owner-side correction and the later `sync_since` pull.
- Row security: own rows, SELECT and INSERT policies, those two grants only. Nothing for anon. One DO block, lock cap 5 s, privilege self-check, rollback commented, as migration 216. OI-310's code half has shipped, so its gate is met.

## D4. The sync

One op, `syncProposalDecisions(userId)`, in the new part file `lib/core/services/sync/sync_proposals.dart`:

1. return when `ProposalsFlag` is off (so with the flag off there is no request at all), the simulation runs, or the owner is not `userId`;
2. `ensureFreshToken`, then each owed event alone, in order: `upsert(..., onConflict: 'user_id,id', ignoreDuplicates: true)`. After every await the owner and the session generation are checked first, and a change ends the whole pass, the read included. A refusal of the event (D2) counts against it and the loop goes on; anything else ends the sending, not the pass;
3. read the user's rows (`_fetchAllRows`, tie-break `id`; a few dozen a year) and merge, also when the sending ended early, so one stuck event never keeps `pulled` false or hides the other devices' decisions.

One pass at a time, with its OWN single flight (the coach outbox's is static and would run a coach pass instead); a call during a pass asks for one more for ITS user (a set of users, as the coach outbox has). A pass reports at most once. Callers: after `decide` (after its append), unawaited; `checkAndSync`, after the session-changes line, unawaited, and only while something is owed or `pulled` is still false, so an ordinary app opening sends nothing (the scale programme asked for no new request at launch; the live server froze on 2026-12-22 under launch traffic); `restoreFromCloudForUser`, after `_settleRestoreMarker`, only when the result succeeded, unawaited (so a new phone has its decisions right after the sign-in); and one awaited leg of `weeklyFullSync`. The op itself reports an outage as `sync_proposal_decisions`, which arms the retry (a `_safeRestoreOp` label would not); a refusal does not.

The design forbids a per-device flag to gate a value that syncs. Here no decision can be made while the flag is off, so there is nothing to disagree about; events owed when a tester switches it off wait for it to come back. The flip deletes the flag and the op then always runs (written in the ship-dark entry).

## Limits, stated

- A decision not yet sent when the user signs out is lost (sign-out wipes the box; the sign-out code is auth and is not touched); the card comes back.
- Another device sees a decision at its next daily sweep, not at each launch.
- Two devices that decide the same card offline: both rows stay, the one that reaches the server last decides, whatever was tapped last.
- A new phone shows no real card until it has been online once.
- After a downgrade to a build older than the stored `v`, decisions last for the run only, and no real card shows (`pulled` cannot be read).
- A refused event still counts on its own device until its fifth refusal. A put that failed is never sent.
- A decline tapped offline on a phone whose clock runs ahead holds nothing back until it is confirmed.
- An offline tap arms the sweep retry. Turning the flag on or off starts no pass; an open web tab reads again only at a sweep.
- Every sweep reads the rows once after the flip.
- The table does not stop a client from sending `created_at`; the app never does (a test).
- The profile export does not hold the decisions (it holds the profile and the logs).

## Tests (red first)

- Store (real Hive, `test/helpers/hive_test_setup.dart`): the order; `seq` after a merge; the clamp (a clock a year ahead still holds a confirmed decline on both devices; a year back brings it back early); unknown code kept and hidden; `fixture` refused; every table check mirrored; newer `v` untouched; garbage in the box; owner change before the put, for each writer; two appends at once; a merge during an append; the same id twice; a rebuild with an append in flight keeps the order; the fifth refusal drops, five answers of a missing table drop nothing; a deleted row leaves; an outcome from another device takes the cloud's content.
- Provider (extends `proposal_decisions_behavioral_test.dart`): a decision survives a new container; another account sees none; `<anon>` is empty; a merged row shows without a restart; two quick taps get two `seq`; a failed write, and then a box event, keep the state; no real card before `pulled`.
- Sync on the stub server (extends the pattern of `session_changes_sync_test.dart`; its `beforeWrite` hook copies rows into the paged tables with a `created_at` and skips a known id): owed events go once, in order, with exactly the live columns and no `created_at` or `updated_at`; a refusal does not stop its neighbour; an outage keeps all owed and a retry sends them; an event that cannot be sent does not stop the read; a coach-outcome pass in flight does not swallow a proposals call; device A to cloud to an empty device B gives the same order and open cards; an account switch during each await writes nothing; flag OFF: no request and no write from any of the four callers.
- SQL in local docker (`test/sql/user_proposal_decisions_local.sh`): each check, own rows only, no update or delete by the client, anon refused, insert-ignore with INSERT and SELECT only, the trigger, the cascade, a second apply refused, the lock cap.
- Pins that move: `sync_write_structure_lib_test` (30 tables; the op joins the allowlist), `sync_domain_interface_test` (`ProposalDecisions` joins its push-only list: one op does both ways), a new source pin of the migration (as `user_session_changes_migration_test`), `restore_completeness_test` (the `checkAndSync` line, `unawaited(syncProposalDecisionsAtLaunch(userId));`, which holds that condition, directly after the session-changes call), `sync_service_public_api_snapshot_test`, `sync_noop_trigger_tables_test`, `sync_retry_controller_test`, `telemetry_event_kinds.dart`, `signed_out_provider_rebuild_behavioral_test` (a `build()` now reads a box), `proposals_flag_off_identity_test`.
- Mutants: each guard, each leg of the order, the clamp, each check of the table.

## Sequence

Plan review twice; the draft SQL and its rehearsal reviewed in round 2; the founder's go; apply, verify read-only, commit file, ledger and schema snapshot; then tests and client; wide run; PR; CI; code review; land.

## Docs

`athlete-state.md`, `sync.md`, `database.md`, `naming_conventions.md`, `sot_registry.yaml` (concept `proposal_decisions`), profile and core services `CLAUDE.md`, the ship-dark note, functionality-flow, `blast_radius.yaml` (the store: platform, its rows are pushed), the design's AS3b line, the plan-review record.

## Review log

Round 1 (v1; A: 2 P1, 4 P2, 7 P3; B: 2 P1, 6 P2, 9 P3; both `needs-changes`):

| Finding | Answer |
|---|---|
| A, B P1 a refused event is sent for ever and decides on one device | D2 `countRefusal`, mirrored checks |
| A, B P1 a box event erases decisions held in memory | D2 `_pending` |
| B P1 the marker rule lands too late, no engine input | D1.6 names AS4a and AS5b; the input is added by the landing that first passes one (an optional argument; adding it now would have no reader) |
| A P2 error classes; the shared name | D4 step 2; the name stays |
| A P2 two contents for one outcome | D2 merge |
| A P2 no trigger function to reuse | D3 |
| A, B P2 no restore after a sign-in; no pair | D4 callers, `pulled`, pins |
| B P2 a wrong clock cancels a decline everywhere | D1.3 clamp |
| B P2 no payload in `decide` | D1 |
| B P2 "missing means raise again" is wrong for synced markers | D1.6 |
| B P2 `build()` on `<anon>`, Hive errors, dispose | D2 |
| A P3 a watermark read | not taken: a few dozen rows a year; the scale programme's one request replaces this read |
| Round 2 (v2, seat C: 6 P2, 18 P3, `needs-changes`): `pulled` reaches no provider | D2 "No card before the first pull" |
| P2 a missing table would drop every owed event | D2 `countRefusal`, D4 step 2 |
| P2 the coach single flight | D4 |
| P2 no kind for a revert; P2 one outcome per accept not in the table | D1.5, D3, before the one apply |
| P2 no non-ASCII case in the rehearsal | the rehearsal |
| P3 | D1, D2, D4, Limits, Tests, the rehearsal |
| Confirming pass (v3): plan `converged`, 8 P3; SQL: one comment word | folded here; the word is fixed |
| After the review: no request at an ordinary launch (the other session's board, 2026-12-22) | D4 callers; a test counts the requests of a launch with nothing owed: none |
| Round 1, the other P3 | F4, D1.2, D1.5, D3, D4, Limits, Tests |
