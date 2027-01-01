---
bug_id: a8d3f5
date: 2026-12-02
batch: oi208-signout-ceiling
status: fixed
blast_radius: platform
symptom: >
  OI-526 gap 2 / OI-208 (data-safety half; the truthful outcome is piece C2).
  `AuthNotifier.signOut()` bounds its teardown with `Future.timeout(20 s)`, which
  ABANDONS the future and does not cancel it: a teardown that outlives the ceiling
  keeps running its four destructive steps (`clearAllData`, the session wipe,
  `auth.signOut()`, `unbindSessionIdentity()`), and by then the user may have
  signed in again. Each step read "the current session" at the moment it ran: the
  wipe took `_currentOwnerFullId` at lock time and deleted the NEW owner's boxes,
  `clearAllData` emptied the new user's boxes and the shared `configBox` / `syncBox`,
  `auth.signOut()` removed whatever session was current, `unbindSessionIdentity`
  unbound whoever was bound. Same user and different user both reach it. This is
  the second candidate named in `c4e7a9` for the 28 Nov iPhone run (`success` plus
  about 30 `Box not found` rows); that trigger is NOT established (see below).
concept: >
  A bounded wait abandons, not cancels, a destructive continuation. The continuation
  reads shared "current" state when it runs instead of the state it was started for.
  Fix: capture the target at the start, and ask a pure, total, fail-open decision
  with live values before each destructive step, using two counters (new sign-ins
  from the auth stream; new Hive sessions opened) because neither alone is right.
sot_registry_entry: >
  sign_out_late_teardown_gate (new); hive_deletion_and_session_helpers,
  singleton_lifecycle_registry, coach_chat_cleared_at, target_history, and other
  cites of the four edited files re-pointed by text after the last edit.
writers:
  - { file: lib/features/auth/providers/auth_provider.dart, method: "_teardown — clearAllData / wipe / auth.signOut / unbindSessionIdentity run on whatever session is current when they run (now gated by _stepMayRun)", line: 1143 }
  - { file: lib/core/services/hive_user_session.dart, method: "_deleteAllFilesForCurrentUserLocked — reads _currentOwnerFullId at lock time and wipes it (now asks stillCurrent inside the lock)", line: 634 }
  - { file: lib/shared/repositories/user_repository.dart, method: "clearAllData — nine tryClear boxes, no notion of whose session (now asks stillCurrent before each)", line: 1244 }
readers:
  - { file: lib/core/services/hive_user_session.dart, method: "_openForUserLocked — the ONLY place a new owner is assigned; now bumps sessionOpenGeneration there", line: 322 }
  - { file: lib/core/services/supabase_service.dart, method: "_doInitialize — attaches the sign-in counter once, in its own try/catch", line: 100 }
  - { file: lib/core/services/guarded_box.dart, method: "wrapUserScopedBox — with the owner null and a live auth user it wraps the REAL open box of that user (why the clear needs differentUserAuthenticated)", line: 265 }
hive_key_prefix: "<root>_<8 hex of the user id>, the seven per-user boxes; shared configBox / syncBox"
hive_key_formula: "HiveUserSession.namespacedBoxName(root, userId)"
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/signout_late_teardown_gate_behavioral_test.dart
related_bugs: [c4e7a9, a2d9f4, 9d5d5e, b7e4c1, d4a8f6, e7b3c5]
recurrence: >
  Not a recurrence of c4e7a9 (the wipe window DURING a sign-out) but its sibling:
  c4e7a9 closed "owner set, box gone" inside one wipe; this closes "the wipe belongs
  to a session that is no longer the one that is current". Same family as 2.65
  (OI-208, a shared helper's swallow defeats every caller's catch): the timeout
  there ends the wait, here the abandoned work still runs. Debugging bug class
  2.180, sibling of 2.44 (an in-flight op plus an account swap; the in-flight op
  is the teardown itself). d4a8f6 added the unbind on the sign-out path; this makes
  it conditional on the departing session still being the current one.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  Strengthened. A late teardown can no longer empty or delete a different user's
  boxes (the cross-account leak class runs the other way too: B's data destroyed
  by A's tail). Layer A and Layer B are untouched. Stated trade: a skipped
  `clearAllData` leaves A's shared-box leftovers (configBox, syncBox including
  `last_full_sync`) readable by the next user until the migrator moves them;
  entitlement is protected by `_crossAccountMismatch()`.
provider_invalidations: none added.
telemetry_op_types: >
  New LOW events: auth_signout_teardown_superseded (the step name only, no uid) and
  hive_session_wipe_superseded (no message; no uid). New
  recordNonFatal reason: auth_session_epoch_attach (the attach failed; init is
  not failed by it).
forbidden_patterns_checked: >
  No by-id deletion of the departing user's files (dropped in plan round 2: B's open
  already closes A's boxes and leaves the files on disk on every account swap, Layer A
  makes them unreadable to B, and a delete could take the files of a user in the
  middle of re-signing-in with unsynced data). No generation bump on the same-owner
  early return (routine `openForUser(A)` calls would then make a legitimate wipe
  look superseded). No `Future<` helper in the slice the existing source-grep pins
  read; `_stepMayRun` sits after the OI-51 method. No new package, no `@internal`
  gotrue API (`onAuthStateChangeSync`).
proposed_fix: >
  `_teardown` captures `TeardownGate.capture()` first (the sign-in counter, the
  generation, the owner, the departing uid) and asks `_stepMayRun(gate, step)` before
  `clearAllData`, the wipe, `auth.signOut()` and `unbindSessionIdentity()`; a
  superseded step is skipped and the others decide for themselves. Three pure, total,
  fail-open decisions in `auth_session_epoch.dart`: `isWipeSuperseded` (another
  user's session is open; or the departing user signed in again; or a new session
  opened after a new sign-in), `isClearSuperseded` (those, plus a different user is
  authenticated now), `isAuthOrUnbindSuperseded` (a new sign-in, or another user's
  session is open, or a different user is authenticated now: the last term covers the
  one-microtask lag of the epoch listener). `clearAllData({stillCurrent})` asks before each box;
  `deleteAllFilesForCurrentUser({stillCurrent})` asks inside `_sessionLock` after its
  owner-null return. `stillCurrent` is TRUE = proceed (the inverse of the decision).
  The counter is attached once in `SupabaseService._doInitialize` in its own try/catch.
  Kill switch: B's `migrationBox['disable_signout_teardown_hardening']` turns B and
  this gate off together (OI-566 removes it).
regression_test_planned: >
  test/contracts/auth_session_epoch_test.dart (the truth table of the three decisions
  with every timeline row of the plan as a named row, the pure attach, a REAL
  SupabaseClient over a stub HTTP client emitting exactly one signedIn per sign-in, the
  wiring of the attach, the generation counter),
  test/contracts/session_wipe_superseded_behavioral_test.dart (the lock held by
  `openForUser(B)`, the wipe queued behind it),
  test/contracts/clear_all_data_superseded_test.dart,
  test/contracts/signout_late_teardown_gate_behavioral_test.dart (the REAL
  `AuthNotifier.signOut()` with real Hive and a stub client: rows kept or wiped, the
  client's session kept or ended, the unbind recorded). The code was written before
  the tests, so there was no red-first run; the protection is the mutation proof below.
  MUTATION PROOF, FIRST PASS: 44 runs (M24 and M24b ran as ONE combined mutant, the
  bump moved from the owner assignment to the start of the open), each applied once to one
  source file with the match count checked to be exactly 1, the four new test files run,
  the original bytes restored (diffed against a backup afterwards). 35 reddened a test:
  otherUserOpen drops `ownerNow != ownerAtStart` 2, drops `ownerNow != departingUid` 1;
  sameUserBack drops either identity 1 and 1; openedAfterSignIn as a bare generation
  change 2; `differentUserAuthenticated` dropped 5, its not-null term 2; the epoch term of
  the auth decision dropped 10, its otherUserOpen term 2; `_failOpen` returning true 2; the
  wipe callback un-negated 5, the clear callback un-negated 3; the clear callback using the
  wipe decision 1; either callback capturing at creation 1 and 1; `passwordRecovery` not
  bumping 1; `tokenRefreshed` bumping 1; the attach error sink throwing 1; the generation
  bumped on the same-owner early return 1 and at the start of the open 1; the wipe callback
  throwing closed 1; the wipe switch polarity 3; `clearAllData` ignoring the callback 2,
  checking only the first box 3, failing closed 1; the auth.signOut and unbind steps
  ignoring `_stepMayRun` 3 and 3; the wipe called without its callback 2, `clearAllData`
  without it 1; the gate captured lazily after the pushes 3; the `gateOff` polarity 1 and the
  `_stepMayRun` switch polarity 6; the clear step using the wipe decision 1; the attach
  removed from `_doInitialize` 1. EIGHT SURVIVED and one was a LOAD ERROR (a dead branch;
  it does not count and was redone as `&& false`): sameUserBack without its not-null term
  (M05), openedAfterSignIn dropped (M07), the departing-uid fallback to the owner dropped
  (M18), the wipe and clear steps ignoring `_stepMayRun` (M31, M32), `_stepMayRun`'s own
  catch flipped to fail closed (M40), the auth step using the wipe decision (M41), the wipe
  step using the clear decision (M43). SECOND ROUND: each got its own test or pin and died
  on a re-run: M05 (a row: nobody authenticated at the start, signed in then out) 1; M07 (a
  row: a new sign-in and a new session, nobody authenticated) 1; M18 (a notifier test with no
  readable uid at the start) 1; M31 and M32 1 and 1 (PRESENCE PIN ONLY: the in-step callback
  and the in-lock check already make the pre-check redundant for the two Hive steps, so no VM
  test can see it ignored; the pin requires each step to be the condition of its own `if`);
  M41 2 (B signs in at the auth step); M43 1 (B signs in at the wipe step, owner still A); the
  in-lock check dropped (M25, redone) 2. EQUIVALENT, stated: M40 reddens nothing because the
  three gate methods it calls are already total through `_failOpen` (the catch is a belt,
  unreachable). As a PURE decision `ownerNow != null` in `otherUserOpen` is NOT equivalent
  (truth-table rows 2 and 16 and notifier test 3 would redden); only at the wipe's in-lock
  call site is it redundant with the owner-null return before it; that mutant was not run.
  B-PASS FOLD ROUND (two seats, no P0/P1): (a) `isAuthOrUnbindSuperseded` gained the live
  `differentUserAuthenticated` term (gotrue sets `currentUser` synchronously and delivers the
  event one microtask later, so the clear was protected in that gap and auth.signOut /
  unbind were not); (b) `TeardownGate.capture` reads each value in its own try, so a throwing
  uid read can no longer blank the owner fallback and make the clear skip itself on a normal
  sign-out; (c) the kill switch is read ONCE, at the capture (`gate.off`), for the callbacks
  and the pre-checks alike; (d) the two new LOW events carry no uid (they post under
  whoever is signed in now, which is the user the step stood down for); (e) rows B1 and B2,
  a generation read DURING an in-flight open, a capture fallback test, the ENGAGED test
  asserting a shared-box row is cleared (the effect of passing no callback), the
  `auth_signout_teardown_superseded` event asserted, the attach pin requiring the real auth
  stream and the error sink. New mutants, each red: auth decision without the different-user
  term 3; `gateOff` always false 1; `gate.off` never captured 1; capture without the owner
  fallback 2; the generation bumped before the closes (N05, combined with its companion) 1;
  the superseded event not logged 1; the attach listening to another stream 1; sameUserBack
  without the departing identity, re-run against the new B2 row 2. The code was written
  before the tests (the plan said red first; that did not happen), so there was no red-first
  run: the protection is this mutation proof.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "auth_session_epoch.dart (new), auth_provider.dart, hive_user_session.dart, user_repository.dart, supabase_service.dart; flutter analyze --no-fatal-infos on the whole project: 0 warnings, 0 errors." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "session_wipe_superseded_behavioral_test (a wipe queued behind another user's open leaves that user's boxes and rows), clear_all_data_superseded_test, signout_late_teardown_gate_behavioral_test rows 1, 4, 6, 8 (real Hive); 630 tests across the neighbouring files pass." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No database, Edge Function or policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "No request shape changed. gotrue 2.27.1 read from the pub cache: signOut(scope local) removes the session synchronously, emits signedOut, THEN calls the server; onAuthStateChange is an unbounded ReplaySubject delivered one microtask after the event; signedIn is emitted by signInWithPassword, signUp with a session, signInAnonymously, exchangeCodeForSession, signInWithIdToken, verifyOTP (non-recovery), setSession, getSessionFromUrl and a web cross-tab SIGNED_IN, and NOT by initialSession, recoverSession or tokenRefreshed. The real-client test pins one bump per signInWithPassword." }
impact_analysis: >
  Every sign-out (settings, profile, confirm-email screen) passes through the gated
  `_teardown`; main.dart's ownership-exception handler calls the wipe and clearAllData
  directly and is NOT gated (unchanged, stated). `clearAllData` has six callers; only
  the teardown passes the callback, so the other five are unchanged. Stated imperfections
  (the plan's section 3): (1) web, a superseded wipe leaves the departing user's
  IndexedDB until that user signs in again or the origin is cleared; native leaves the
  files on disk like every account swap; (2) a late wipe already inside `_sessionLock`
  when a new open queues behind it holds the lock until it finishes, a wedged
  `Box.close` blocks the new open; (3) a `signedIn` that is not a new sign-in (a
  spurious event for the same user: `setSession`, `getSessionFromUrl`, `verifyOTP`,
  `exchangeCodeForSession`, or a web cross-tab SIGNED_IN) makes the WHOLE teardown skip,
  all four steps, while the user is still authenticated: the sign-out silently does
  nothing, the user stays signed in with their data (the epoch window is the whole teardown,
  including the two 2 s pushes) and the caller sees no outcome until piece C2 reports
  `superseded`; refresh and recovery emit `tokenRefreshed` / `initialSession`, not `signedIn`; (4) in the skipped-clear rows A's shared-box
  leftovers survive to B, and a supersession that lands BETWEEN the boxes of one
  `clearAllData` leaves that session half-cleared (the first boxes empty, the rest kept;
  the callback is asked before each box and the check and the clear start in one
  synchronous segment); (5) the listener runs one microtask after the event, so a
  continuation queued before it can still call `auth.signOut()`; (6)
  `unbindSessionIdentity` spans several awaits after its check; (7) main.dart's handler
  is ungated; (8) the OUTCOME of a timeout is still invisible to callers: piece C2.
---

# A late sign-out teardown cannot wipe, sign out or unbind a new sign-in

## Writer / reader map

See the front matter. The teardown is the single writer of the four destructive
effects at sign-out (`auth_provider.dart:1143`, called through
`AuthNotifier.signOut()` from `perform_sign_out.dart:19-42`,
`settings_screen.dart:355-375` and `confirm_email_screen.dart:242-256`; other paths:
`main.dart:151-196`, `reset_password_screen.dart:98-118`). The readers of "who is
current" are `_currentOwnerFullId` at lock time, `Supabase.currentSession`, and the
device identity binding; the new session event is `_openForUserLocked`
(`hive_user_session.dart:322`, the only new-owner assignment) and the Supabase
`signedIn` event.

## The two counters, and why neither alone is enough

The new-session counter moves when a new owner is assigned. It does NOT move when
the same user signs in again (the open takes the same-owner early return), and it
DOES move when the departing user's own first open was still in flight when the
sign-out began. The sign-in counter moves on every `signedIn` and `passwordRecovery`,
which a spurious event also produces. So each decision combines them with the owner
and the live auth uid (the table in `auth_session_epoch_test.dart` names every
timeline). A bare generation change is deliberately not a supersession.

## Not established

That this window produced the 28 November iPhone run (`success` plus about 30
`Box not found` rows). `c4e7a9` names two candidates (a restore whose last check lands
inside the wipe, and this late teardown); this piece closes the second as a
possibility but nothing observed proves it was the cause. Which trigger produced the
two `HiveUserSession not opened` rows of 2026-12-01 is OI-540's question, also not
established.

## Left open

OI-526 and OI-208 stay open: piece C2 (`oi208-signout-outcome`) makes the outcome of
a timed-out sign-out truthful to its callers and gives it a recovery; the device
checks of the programme are bunched at its end; OI-566 removes the kill switch.
Plan and four review rounds: `docs/plans/oi208-signout-ceiling.md`.
