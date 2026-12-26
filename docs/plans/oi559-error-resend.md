# Plan: OI-559, re-sent error reports (programme step 1)

Programme: `docs/plans/2026-12-01-signout-foodlog-followups.md`. Base: `main` at `a03a260b`.
Tier: platform (`sync_service.dart`, `lib/core/services/sync/**`); `subscription_service.dart` is account.
Client only: no server or database change.
Status: CONVERGED. Review 1 (14 findings), review 2 (13), review 3 on v3: converged, no P0/P1, five
findings folded in (section 8).

v3 makes the design SMALLER. Gone: queueing a live `rate_limited` answer; deleting another account's
entry; attempt counters, drop-after-N and the drop report. The only ways an entry now leaves the queue:
it was inserted, the 50 cap, a data wipe, or it is not a report at all (4.3).

## 1. Writers, readers, removers
- Writer of the queue (`syncBox['pending_telemetry_failures']`, cap 50, newest at index 0):
  `SyncService._enqueueTelemetryFailure` (`sync_service.dart:3018`). Only caller: the catch of
  `_reportSyncFailure` (`:3138`), reached when `ensureFreshToken` or the `log-client-error` invoke
  throws. The invoke has no timeout. Stored: `op_type`, `error` (redacted, then `substring(0, 500)`),
  `queued_at` (`DateTime.now()`, no zone).
- Reader: `drainTelemetryQueue` (`:3046`), called unawaited from `checkAndSync` (`:1106`), whose only
  caller is `splash_screen.dart:203`: about one drain per cold start. It stays public.
- Removers today: the cap trim, the drain's final `put`, and `UserRepository.clearAllData` (clears
  `syncBox`): `auth_provider.dart:1157`, `:1328`, `main.dart:77`, `:171`, `restoring_screen.dart:373`,
  `delete_account_screen.dart:112`.
- `SyncRetryController.noteFailure` ignores a `String` error (`sync_retry_controller.dart:233`);
  `RestoreFailureCollector.note` acts only inside a restore zone. The OI-559 entry said otherwise;
  corrected in this branch.
- Server: requires `error_code`, a valid `platform`, a `client_version`; cuts `error_code` at 64 and the
  message at 2000; takes the user from the JWT; when the daily budget is used it answers 200
  `{ok: true, rate_limited: true, next_window_at, priority_lane}` without inserting; an insert answers
  200 `{ok: true, priority_lane}`.
- Alert (migration 147): collapses on `(user_id, left(error_message, 200), second of created_at)`;
  unanchored regexes over the message.

## 2. History
`f7b2c9` (one `client_errors` writer per failure), `e8c3a1` (every sink redacts), `9d12af` (reports
silently lost; the server budget and the client cooldown are its deliberate design). Recurrence of the
`9d12af` class: full diagnose template.

## 3. Defects
- D1: `queued_at` is never sent, so `created_at` is the send time.
- D2: a re-send reads `error_code` `String`, carries the send-time client version and `retry_count` 0.
- D3: `_reportSyncFailure` never throws; a failed re-send re-queues, then the drain writes its empty
  `remaining` over the queue. Lost.
- D4: an entry queued by a live failure during a drain is overwritten by the same write.
- D5: no single flight (no second signed-in caller found: theoretical; cheap to close).
- D6: a queued entry is sent, and filed, under whoever is signed in.
- D7: `SubscriptionService.refreshFromSupabase` makes TWO posts per failure. `_logRefreshFailure`
  sends `{type, message}`, which the server always refuses. The next line,
  `recordNonFatal(reason: 'subscription_refresh_from_supabase')` without `skipServerPost`, already
  sends a complete redacted report. Nothing is lost; the first request is dead.

## 4. Design
New standalone file `lib/core/services/sync/telemetry_resend_queue.dart` owning the queue, with seams
(box, live user id, `prepare`, `send`, send time limit, clock). The `SyncService` constructor touches the field, so its listener is
attached at construction; `_onUserChanged` never recreates it.

### 4.1 Origin is captured when the failure happens
In `_reportSyncFailure`, right after `RestoreFailureCollector.note` (still first) and before any
await, ONE call that cannot throw builds `origin`: `uid` = live id (`SyncService._liveUserId`), else the
LAST KNOWN id; `signed_out` = live id null; `queued_at` UTC ISO-8601; `client_version`; `retry_count`.
LAST KNOWN id: the queue keeps the last non-null value of `HiveUserSession.currentOwnerListenable`
(seeded at attach; `hive_user_session.dart` is not edited). In memory only: a failure raised signed out
in a fresh process has `uid` null.

### 4.2 Text and fields
One pure `cleanText`: redact, then remove U+0000 and unpaired surrogates. At enqueue: `cleanText`, then
the 500 cap (never splitting a surrogate pair). At send: `cleanText` AGAIN (old entries), then the
suffix. Stored keys: `id`, `op_type`, `error` (the key the old drain reads), `queued_at`, `error_code`,
`uid`, `signed_out`, `client_version`, `retry_count`.

### 4.3 Drain
Single flight (cleared in `whenComplete`); catches Errors and Exceptions; each entry is handled inside
its own try, so one entry cannot abort the pass. Age is LIST POSITION (index 0 newest), never a
timestamp comparison.
Start: in one synchronous read-modify-write, remove anything that is not a Map with String `op_type`
and `error` (it can never be sent; `debugPrint` the count), and give an `id` to entries without one.
The pass checks for a live user BEFORE this: with none it reads and changes nothing.
Take the id list, oldest first. Visit each id AT MOST ONCE; entries added during the pass wait.
For each id: re-read the box; if gone, skip; nothing is ever written back from an earlier snapshot.
1. No live user: STOP, change nothing.
2. `uid` non-null and not the live user: KEEP, skip, continue. It is sent when that account is live
   again; the cap and the sign-out wipe bound it.
3. `uid` null: send under the live user (owner unknown).
4. Build the body. Then the queue awaits `prepare()` (production: `ensureFreshToken`), applies rules
   1 and 2 AGAIN itself, and runs `send(body).timeout(limit)` (30 s, injected so a test can shorten
   it). Production `send` invokes directly, not through `_reportSyncFailure`, with its own
   `ensureFreshToken` mention within 15 lines above (the gate) and outside the
   `_reportSyncFailure`-to-next-`///` slice.
   A failure BEFORE the send while handling this one entry (field parsing, text cleaning, stamp)
   keeps the entry, moves it to index 0, continues, and counts towards the 3 of rule 5. A failure of
   `prepare()` is not about the entry: keep it where it is, STOP.
   `error_code` = stored non-empty String, else `String`. `client_version` / `retry_count` = stored when
   well typed, else current and 0. Suffix: ` [re-sent; queued <stamp>]`; `; signed out` before `]`
   only when `signed_out == true`. `<stamp>`: a parseable UTC value to the second with `Z`; a zoneless
   old value to the second followed by ` device time` (no `signed out`, nothing records it); a missing
   or unparseable one is `time unknown`.
5. Result of the send:
   - INSERTED means the response data is a Map with `ok == true` and no `rate_limited == true`:
     remove that id from a fresh read.
   - `FunctionException` 400, 413 or 500 (this entry may be refused): keep it, MOVE it to index 0 in
     a fresh read so it cannot stay in front, continue; STOP after 3 such answers in one pass.
   - Anything else (rate limit, a 200 that is not an insert, transport, timeout, 401, 403, 408, 429,
     502 to 504): keep it where it is, STOP.
Nothing is dropped for failing.
Position is age for new entries; a refused entry moved to index 0 stops being in age order (section 5).

### 4.4 The live path
`_reportSyncFailure` keeps its single inline `functions.invoke` and its current response handling; only
its catch changes, passing the captured origin to the queue. `drainTelemetryQueue` delegates.
A live `rate_limited` answer is NOT queued: it is the server's deliberate budget (`9d12af`), and
queueing during a storm would push older, more useful entries out of 50 slots.

### 4.5 D7
Delete `_logRefreshFailure` and its call. The `recordNonFatal` beside it is the report. Update its
comment, and the sink list in `lib/core/services/CLAUDE.md`.

### 4.6 Kill switch
CLAUDE.md 4.6 requires one for a sync path. `SyncFlags.telemetryResendFixEnabled`, off only when
`configBox['disable_telemetry_resend_fix'] == true`; an unreadable box means ON. Off: the old enqueue
and drain bodies verbatim. It is NOT a field rollback (OI-95: operable only in a debug build; sign-out
clears `configBox`); the field rollback is reverting the merge. The old drain can read new entries (it
uses `op_type` and `error`). Removal filed on the board. D7 is not behind it.

### 4.7 Sign-out clears the queue: KEPT
Keeping reports across a wipe needs a store the wipe does not clear, holding one account's error text
while another is signed in. Recorded on the OI entry as a decision.

## 5. Accepted effects (diagnose document and OI entry)
- Delivery is at least once: a post that succeeds after the timeout, or a process killed between insert
  and removal, is sent again and counts twice in the alert.
- Old reports can arrive after an outage dated at send time and count towards the migration 147 alert,
  which can page for an outage that is over; the suffix says so. The suffix matches no alert regex and a
  seconds-only stamp cannot form `57014`. Below 200 characters the suffix is part of the collapse key.
- Web tabs each hold their own copy of `syncBox`; a stale tab's write can bring back an entry another
  tab sent or wiped (a duplicate; the owner rule still applies to it).
- Owner: unknown for a signed-out failure in a fresh process; an operation of account A that fails
  after B signed in is stamped B.
- A server rate limit stops the pass until the next launch.
- A permanently refused entry stays until the cap or a wipe; each pass spends at most 3 requests on
  refusals. Moved to index 0, it counts as the newest, so the cap trims really newer entries first;
  during a server database outage (it answers 500) each pass moves up to 3 old entries that way.
- With 4 or more refused reports older than good ones, the good ones go out after about one
  launch per 3 refused (each refused one moves to the front; progress is certain).
- A failure report arriving while sign-out clears `syncBox` can come back after a restart (Hive's
  clear and a put racing; the old code had the same race). A pass that joins another account's
  still-running pass can leave the new account's reports to the next launch.
- An answer outside 400/413/500 that always hit one particular entry (none observed) would hold the
  front until the cap or a wipe.
- Low-priority `rate_limited` posts, live ones here and `recordNonFatal` / `logEvent` ones, are dropped
  by design. Those other posts and the dead-letter post have no queue.

## 6. Tests
A. `test/sync/telemetry_resend_queue_behavioral_test.dart` (real Hive box, fake `prepare` and
`send`): a user change inside `prepare` sends nothing of another account's entry; a `send` that never
completes ends at the injected limit and a later pass runs; an entry whose preparation throws does not
block the ones behind it; failed re-send
stays; entry added during a pass survives and waits; original type, version, retry count and time sent;
redact and sanitise at send, suffix after both, with an old-format entry (surrogate split, U+0000,
`device time`, no `signed out`); missing and wrong-typed fields; non-Map and bad-shape entries removed,
the rest sent; another account's entry kept and skipped, sent when that account is live; no live user
before or during a pass changes nothing; unknown owner sent; ten transport failures lose nothing; a 400
entry gets exactly ONE attempt in a pass and moves to index 0 while others send; three refusals stop;
rate limit (the reply carries `ok: true` AND `rate_limited: true`) and a 200 `{}` keep and stop; box cleared inside `post` stays empty, no further post; timeout
then late success keeps the entry; two concurrent drains send once; cap.
B. Through `SyncService.instance` (`reportSyncFailure`, `drainTelemetryQueue`) with
`SupabaseService.clientOverrideForTest`, `SyncStubServer` and
`debugCurrentUidResolverForTests`; the stub gains an awaited `/functions/` responder (status, body),
default unchanged. Cases: the user id changes DURING the live post and the entry keeps the first one;
signed out after A gives `uid` A and B's drain sends nothing of it; a failed live post is queued with
type and origin; a live `rate_limited` (`ok: true` too) is not queued; switch off gives the old enqueue and drain; an
unreadable `configBox` means ON.
Build step 1, before any fix: through `drainTelemetryQueue` with a failing post, the same entry is still
queued after one drain. It must FAIL on the unchanged code; if it does not, stop and correct the plan.
C. D7: `subscription_service.dart` contains no `log-client-error`, and the
`subscription_refresh_from_supabase` `recordNonFatal` does not pass `skipServerPost` (presence only).
Pins: `closeout_maintenance_test` gets NEW pins on the new class and call sites; `sync_telemetry_test`
needs exactly one `functions.invoke('log-client-error'` between `_reportSyncFailure` and the next `///`,
so the drain's invoke sits elsewhere; its count of 77 caller pairs must not move (no `recordNonFatal`
followed by the text `_reportSyncFailure(` in the new file, comments included);
`sync_retry_controller_test` reads 1800 stripped characters from `_reportSyncFailure`;
`streak_reckon_restore_settled` T9 needs `note` first; `edge_function_token_freshness_test` needs its
`ensureFreshToken` count. Gates: G1, G2 (no `?? DateTime.now()`),
`check_authed_invoke_fresh_token` (`ensureFreshToken` within 15 lines above the new invoke).
Mutations: each guard of D1 to D7 removed one at a time reddens a test.

## 7. Other files in the commit
Diagnose document; `docs/sot_registry.yaml` (new concept `telemetry_resend_queue` with a behavioral test
path; ranges of every entry citing the two services remapped); `docs/naming_conventions.md` (switch
key); `test/helpers/sync_stub_server.dart`; `lib/core/services/CLAUDE.md`; the OI board (OI-559
corrected and closed when "Done when" is met; the switch's removal filed).

## 8. Review findings and where each went
Review 1: owner of signed-out and late-read owner: 4.1. No live user deleting: 4.3.1. Five offline
drops: 4.3.5 (no drops at all now). Clear during a drain, hung post: 4.3. Version and retry count: D2.
Weak old-code test: 6 B. Alert effects: 5. Live rate-limited: 4.4 (withdrawn after review 2). Removers,
D5, pins, registry, old entries, suffix order: 1, 3, 4.2, 4.3, 6, 7. Refresh report: D7.
Review 2: 1 the D8 fix would have written two rows: D7 and 4.5 delete the dead call instead. 2 live
guards untestable through the queue: 6 B. 3 old entries unsanitised: 4.2. 4 bad types, mixed stamps:
4.3. 5 one attempt per pass: 4.3. 6 rate-limit eviction: 4.4. 7 deleting another account's entry:
4.3.2 keeps it. 8 duplicates: 5. 9 listener attach: 4, 4.1. 10 "inserted": 4.3.5. 11 old entries
labelled signed out: 4.3.4. 12 missing effects: 5. 13 notes: 6, 7.
Review 3 (converged): 1 a per-entry preparation failure could stick the head: 4.3.4. 2 the user
re-check and the time limit were unreachable by tests: `prepare` / `send` seams, 4.3.4, 6 A. 3 the
rate-limit reply carries `ok: true`: 1, 6. 4 id assignment before the live-user check: 4.3. 5 effects
of moving to index 0: 4.3, 5.
