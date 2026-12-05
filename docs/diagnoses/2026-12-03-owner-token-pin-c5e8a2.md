---
bug_id: c5e8a2
date: 2026-12-03
batch: oi564-push-snapshot-owner
status: fixed
blast_radius: platform
symptom: >
  OI-564. `SyncService.pushSnapshotNow` compiled user A's daily snapshot from A's local
  Hive, then sent it to the `daily-snapshot` Edge Function, which files it under the
  user of the TOKEN (`getUser(token)`). The supabase SDK reads that token at the last
  moment: `callFunction` awaits `ensureFreshToken()`, `retryColdStart` sleeps 2/6/12 s
  between cold-start re-sends, `FunctionsClient.invoke` awaits a JSON isolate encode,
  and `AuthHttpClient.send` awaits `getSession()` before `putIfAbsent('Authorization',
  ...)`. An account swap A -> B in any of those awaits posted A's snapshot (plan, logs,
  coach context) into B's `user_daily_snapshots` row. The only guard was on the
  RESPONSE mirror (e7c1a9). Same shape at `_syncUserPreferences`: A's notification
  preferences are read from Hive, the `user_preferences` upsert is awaited, then the
  `merge_notification_preferences` RPC (keyed on `auth.uid()`) went out with no owner
  check at all, so a swap merged A's settings into B's row. Read from the code; never
  observed on a device (pre-launch, test accounts only).
concept: >
  A push that carries one user's own local data to an endpoint that takes the user
  from the TOKEN must bind that user's token to the request when the payload is built.
  An owner check before the send is not enough on its own: the SDK reads the token
  after further awaits. A caller-supplied `Authorization` header wins
  (`{..._headers, ...?headers}` in functions_client 2.7.1, `setHeader` copy in
  postgrest 2.9.1, `putIfAbsent` in supabase 2.16.0 `AuthHttpClient`), so the token
  read once, in the same synchronous step as the owner check, travels with every send
  of that push, cold-start re-sends included. Industry pattern: bind credentials at
  request construction.
sot_registry_entry: owner_token_pin (new)
writers:
  - { file: lib/core/services/sync_service.dart, method: "_ownerBearerFor — refresh, then in one synchronous step read currentSession, check the owner, check exp, return 'Bearer <token>' (new)", line: 780 }
  - { file: lib/core/services/sync_service.dart, method: "pushSnapshotNow — the pin before both sends; was the unpinned callFunction / raw invoke", line: 1372 }
  - { file: lib/core/services/sync/sync_profile.dart, method: "_syncUserPreferences — the pinned merge_notification_preferences RPC (setHeader); had no owner check", line: 742 }
readers:
  - { file: supabase/functions/daily-snapshot/index.ts, method: "handler — getUser(token) then userId = user.id; files the snapshot under the token's user", line: 665 }
  - { file: supabase/migrations/123_merge_notification_preferences_rpc.sql, method: "merge_notification_preferences — INSERT ... VALUES (auth.uid(), p_prefs, now()) ON CONFLICT merge", line: 79 }
hive_key_prefix: none (no key added or changed; the payloads are read as before).
hive_key_formula: none.
sync_methods: pushSnapshotNow (both the callFunction branch and the disable_pushsnapshot_via_callfunction raw-invoke twin), _syncUserPreferences (the RPC leg only; the user_preferences upsert carries user_id and is RLS-protected).
restore_methods: none changed.
cloud_table: user_daily_snapshots (via the daily-snapshot Edge Function), user_preferences (via merge_notification_preferences).
cloud_columns: none changed.
contract_test_path: test/sync/owner_token_pin_behavioral_test.dart
related_bugs: [e7c1a9, d7b1f8, e5c2d1]
recurrence: >
  Recurrence of the e7c1a9 class at the same function: e7c1a9 (H1b) guarded the
  RESPONSE side of pushSnapshotNow (the coach_memory mirror) and left the SEND side
  open, the guard-without-its-mirror class (memory feedback_mistake_guard_without_its_mirror).
  d7b1f8 put an owner check on the refresh join (`coalescedRefresh`), which returns null
  to a caller whose identity changed, but the token the SDK finally attaches is chosen
  later. e5c2d1 established "check the owner AT THE SINK"; this batch shows a sink check
  is still one await too early when the SDK picks the token itself, so the token is
  pinned instead. Prior fix applied: the sink-side check, extended by the pin.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  This IS the guard. `_ownerBearerFor(userId)` returns null (the push is skipped, LOW
  event `owner_token_pin_skip`, no failure report, nothing sent) when the live auth
  session is absent or another user's; otherwise every send of the push carries the
  pinned token of `userId`, whose data the payload is, so the server can only file it
  under that user. `userId` is what `_ensureSessionOpen` returned: in production the
  auth uid read at entry (it opens the Hive session for that uid, which the compile
  reads), so the invariant is "auth uid at entry == auth uid at send". The existing
  coach_memory response guard (e7c1a9) is unchanged.
provider_invalidations: none.
telemetry_op_types: >
  New LOW event `owner_token_pin_skip` (message `sink=daily-snapshot` or
  `sink=merge_notification_preferences`, no uid). A token past `exp` after a failed
  refresh throws StateError into the existing catches, reported as `push_snapshot` /
  `upsert_user_preferences` exactly as any failed push (not outage-shaped, so
  `SyncRetryController` does not arm).
forbidden_patterns_checked: >
  No per-attempt guard inside `SupabaseService.callFunction` (design X, four review
  rounds; rejected for Y: it edited the shared auth path of ~25 callers for one bug).
  No reading of `ensureFreshToken`'s return value for the decision (its owner check reads
  `currentUser`, null in unit tests, so tests and app would take different branches).
  No gotrue `Session.isExpired` (its 30 s margin is shorter than the pin needs: the pinned token must outlive the ~20 s cold-start backoff, so the rule uses its own 60 s minimum).
  No stamp guard before `_setTimestamp(last_snapshot_sync)`: `syncBox` is ONE shared
  device box, and the stamp follows a push that went out under the right token. No token
  in any debugPrint. No `deleteBoxFromDisk`, no global owner lock (deadlock class c4e7a9).
proposed_fix: >
  One helper `SyncService._ownerBearerFor(userId)`: `await _supabase.ensureFreshToken()`,
  then synchronously `final s = _supabase.client.auth.currentSession;` -> null when
  `s == null || s.user.id != userId`; `throw StateError` when the token has under 60 s left
  (`_kOwnerPinMinTokenLife`: gotrue's 30 s margin, inside which the SDK's own
  `getSession()` refreshes on every send and aborts when that fails, + the ~20 s
  backoff + slack; null expiresAt = not expired); else `'Bearer ${s.accessToken}'`.
  `pushSnapshotNow`: after `compileDailySnapshot()`, null -> `_logOwnerPinSkip` and
  return; else `ownerAuth = {'Authorization': bearer}` passed as `headers:` to both
  `callFunction('daily-snapshot', ...)` and the raw-invoke twin (which keeps its own
  `ensureFreshToken()` line for `check_authed_invoke_fresh_token`). `_syncUserPreferences`:
  after the upsert, the RPC builder is sent as `rpc.setHeader('Authorization', bearer)`,
  or skipped. Test hook `SyncService.debugAfterOwnerPinForTests` (null in production)
  runs between the pin and the send at both sinks. Kill switch
  `configBox['disable_owner_token_pin']` (one key for both sinks; set -> `headers: null`
  and the plain `await rpc`, byte-identical to the old calls); removal OI-576.
  Accepted deltas (stated in the plan): a token with under 60 s left after a failed
  refresh no longer reaches `callFunction`'s hard refresh (snapshot) or the SDK's
  `getSession()` refresh (RPC), so that push waits for the next trigger (no data loss,
  the snapshot is recompiled each push; inside 30 s the SDK aborted it anyway); the
  60 s minimum means a pinned token cannot die during the ~20 s backoff;
  signed out with the Hive session still open is now a skip, not a "No active session"
  failure report.
regression_test_planned: >
  test/sync/owner_token_pin_behavioral_test.dart, 17 tests over real HTTP against a
  loopback server that records the Authorization each request arrived with; the swap
  lever is the real supabase auth session (setInitialSession, or a refresh answer for
  another user); tokens are minted unsigned JWTs because gotrue reads expiresAt from the
  token's exp. Snapshot: T1 steady (one send under A, stamped), T2 swap inside the
  refresh (nothing sent, skip event, not stamped, no failure report), T3 swap during the
  503 backoff (both sends under A), T4 swap after the pin (A), T5 no auth session (skip,
  no report), T7a/T7b the raw-invoke twin (T2's and T4's swaps), T8 kill switch (the
  re-send goes out under B: the old behaviour), T9 token past exp after the refresh (no
  send, `push_snapshot` StateError reported, no skip event), T10 the Hive-side uid follows
  the session as in production (the check must compare with the captured userId), T11a a
  token with 45 s left after a failed refresh (refused, reported), T11b 90 s left (sent
  under A). Preferences, through the
  public pushUserPreferencesForSyncDomain: P1 steady (one RPC under A), P2 swap while
  the user_preferences upsert is in flight (the upsert went out, no RPC, skip event), P3
  swap after the pin (A), P4 kill switch (the RPC under B), P5 a dead token after the
  refresh (the upsert went out, no RPC, `upsert_user_preferences` StateError).
  MUTATION PROOF (scratchpad runner: restore both files from a backup, one perl edit,
  `grep -c` of the mutation marker = 1 for every mutant, run the file, restore, `cmp`
  byte-identical at the end): M1 owner check removed (`if (s == null) return null`) ->
  P2 T2 T7a red; M2 pin dropped from the callFunction branch -> T3 T4; M3 pin dropped
  from the raw-invoke twin -> T7b; M4 the session read and owner check moved BEFORE the
  refresh -> T2 T7a T9; M5 expiry rule disabled -> T9; M6 kill switch inverted -> P2 P4
  T2 T3 T5 T7a T8 T9; M7 helper always returns null -> P1 P3 T1 T2 T3 T4 T7b T9; M8
  `setHeader` dropped from the RPC -> P3. 8 mutants, 8 killed. B-PASS ROUND: seat B ran 4
  mutants and found 2 survivors of the 13-test file: the owner check against `_liveUserId`
  (the harness held the Hive-side uid at A) and a 30 s expiry margin (T9 sat far from the
  threshold); seats A and B also showed a pinned token could die during the backoff. Fold:
  the 60 s minimum life, T10, T11a, T11b, P5. Second runner (same protocol, loadErr=0 for
  every mutant): MA margin 30 s -> T11a red; MA0 margin 0 -> T11a; MT margin 300 s -> T11b;
  MB check against `_liveUserId` -> T10; M5 expiry rule off -> P5 T11a T9. 13 author
  mutants, 13 killed; seat B's M-C (`await rpc`) and M-E (refresh removed) killed too. The
  code was written before the tests (no red-first run): the protection is the mutation proof.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_service.dart (helper, pin, kill switch, hook) and sync/sync_profile.dart (the pinned RPC); flutter analyze --no-fatal-infos on the whole project: 0 errors, 0 warnings; the new test file 17/17 green; 13/13 author mutants killed plus the two B-pass seat mutants that survived the first file." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No key or box changed. The tests run on real Hive (setUpHiveForTests): the snapshot is compiled from A's boxes and the preferences read from A's userBox, as in the app." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed or deployed; the server binding is OI-575 and needs its own deploy go." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "merge_notification_preferences is SECURITY INVOKER and inserts auth.uid() (migration 123 line 79): the pinned token decides the row, which is the point of the pin. The user_preferences upsert carries user_id and is protected by user_preferences_insert_own / _update_own (auth.uid() = user_id), so it is not this class." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Request bodies unchanged; only the Authorization header is now supplied by the caller. Package sources read from the pub cache: functions_client 2.7.1 merges {..._headers, ...?headers}; supabase 2.16.0 AuthHttpClient.send uses putIfAbsent; postgrest 2.9.1 setHeader returns a copy with {..._headers, key: value}; the loopback tests read the header the server received." }
impact_analysis: >
  Pre-launch (CLAUDE.md section 1): every account is a test account, so no real user
  data crossed accounts; the leak needed an account switch on one device during a push.
  After this batch the two sinks cannot file one user's data under another. Siblings of
  the same class are on the board: OI-571 (RPC sinks with an owner check but the same
  getSession window), OI-572 (coach calls), OI-573 (subscription / billing / referral /
  body assessment), OI-574 (day swap, weekly report, delete account), OI-575 (server
  binding, needs a deploy go), OI-576 (this kill switch). The founder chose this
  batch's scope on 2026-12-03 (asked "Add the notification-preferences fix to this
  batch?", answered "Yes, add it"). Behaviour change for a signed-in user: none in the
  normal case (the same request with an explicit header carrying the token the SDK would
  have attached).
---

# OI-564 — bind the pushing user's token to the push (c5e8a2)

See the frontmatter. Plan: `docs/plans/oi564-push-snapshot-owner.md` (v9; design Y chosen by the founder over the converged design X after a fifth review). Closure ledger: `docs/audit/oi564-push-snapshot-owner.closure.yaml`. Registry concept: `owner_token_pin`.
