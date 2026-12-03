---
bug_id: d9c4f1
date: 2026-12-03
batch: oi208-signout-outcome
status: fixed
blast_radius: platform
symptom: >
  OI-208 (and the outcome half of OI-526 gap 2, piece C2). `AuthNotifier.signOut()`
  returned `Future<void>` and swallowed everything: a teardown that hit its 20 s
  ceiling, or one whose steps the OI-526 gate (C1, `a8d3f5`) skipped, returned
  NORMALLY to every caller. The three callers (`settings_screen.dart`,
  `confirm_email_screen.dart`, `perform_sign_out.dart`) wrap the call in a try/catch
  that releases the device identity when something THROWS, and nothing throws for a
  ceiling, so none of those guards could react. Two reachable shapes: (1) the ceiling
  fires inside `auth.signOut()`'s network call (the two-tab web wedge): the session is
  already gone (gotrue removes it synchronously BEFORE the network call) but the
  identity may stay bound and nobody is told; (2) the ceiling fires BEFORE step 3
  (a push, `clearAllData`, or the wipe waiting on `_sessionLock`): the user is STILL
  SIGNED IN with partly wiped boxes and the caller navigates to `/sign-in` as if
  signed out (the router bounces them). A third, found by C1: a spurious same-user
  `signedIn` makes the gate skip all four steps and the user stays signed in.
concept: >
  A shared method that bounds work with a timeout must report what is TRUE afterwards
  (is the session gone, was a step skipped, did a ceiling or a throw happen), not
  whether an exception escaped. After a bounded wait that ABANDONS work (bug class
  2.180) it also owes a bounded recovery gated by the same supersession rule, and any
  notice must stay true whatever the abandoned work does next.
sot_registry_entry: >
  sign_out_outcome (new); sign_out_late_teardown_gate and every other concept that
  cites auth_provider.dart or auth_session_epoch.dart, re-pointed by text after the
  last edit.
writers:
  - { file: lib/features/auth/providers/auth_provider.dart, method: "signOut / _performSignOut — returned void and swallowed the ceiling and every throw (now returns SignOutOutcome, owns the gate and the run token)", line: 1122 }
  - { file: lib/features/auth/services/sign_out_runner.dart, method: "classifySignOut / runSignOutBounded (new) — the one decision and the ceiling + recovery", line: 1 }
  - { file: lib/core/services/auth_session_epoch.dart, method: "TeardownGate.skippedSteps — written by _stepMayRun in production so the outcome can tell superseded from completed", line: 238 }
readers:
  - { file: lib/features/profile/screens/settings_screen.dart, method: "_SignOutButton onTap — assigns the outcome, shows the notice, leaves for /sign-in only if shouldLeaveForSignIn", line: 357 }
  - { file: lib/features/auth/screens/confirm_email_screen.dart, method: "SIGN OUT onTap — same", line: 244 }
  - { file: lib/features/profile/screens/profile/perform_sign_out.dart, method: "_performSignOut — same", line: 19 }
  - { file: lib/core/router/app_router.dart, method: "_authRedirect / postSessionRedirect — reads signOutInProgress on the authenticated branch only", line: 848 }
  - { file: lib/core/services/supabase_service.dart, method: "ownSignOutRunning of the web cross-tab sign-out reload — second reader of signOutInProgress, lifetime unchanged", line: 128 }
hive_key_prefix: none.
hive_key_formula: none.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/signout_outcome_behavioral_test.dart
related_bugs: [a8d3f5, d4a8f6, e7b3c5, 9d5d5e, c4e7a9]
recurrence: >
  The fix half of debugging bug class 2.65 (a shared helper's swallow defeats every
  caller's identical catch; first seen as OI-208 / `d4a8f6`): the shared contract
  changed instead of a fourth copy of the catch being added. Sibling of 2.180
  (`a8d3f5`, a bounded wait abandons, not cancels): C1 made the abandoned work safe,
  this reports it and recovers. Third instance of "a defensive wrapper cannot exceed
  the vocabulary of the thing it wraps" on this method (OI-51 `e7b3c5`, `d4a8f6`, now).
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  Unchanged and respected. The recovery's release of the device identity is gated by
  C1's `authOrUnbindSuperseded` (a new sign-in, another user's session open, or a
  different user authenticated stands it down), the outcome for another user's
  sign-in is `superseded` (silent), and a user who is still signed in is never
  released. Stated residual: a release already inside a platform channel, or its tail
  after the 3 s bound, can land after a new sign-in (the same exposure as C1's late
  `unbindSessionIdentity`, diagnose `a8d3f5` impact item 6; `Future.timeout` abandons,
  it does not cancel).
provider_invalidations: none added.
telemetry_op_types: >
  New LOW events, no uid: auth_signout_ceiling_hit (reason=ceiling|throw),
  auth_signout_recovered (attempted), auth_signout_unrecovered (reason=bound|throw),
  auth_signout_not_signed_out (reason=survivor|spurious_signed_in). Existing
  auth_signout_teardown_incomplete and auth_signout_teardown_superseded unchanged.
forbidden_patterns_checked: >
  No stand-down flag for the abandoned teardown (built in plan v3, removed in round 3:
  `_stepMayRun` was its only reader, so a wipe already waiting inside `_sessionLock`
  or a `clearAllData` mid-loop ran anyway, leaving the user signed in with emptied
  boxes: worse than C1 alone; the notice is hedged instead). No `stillCurrent` in
  `releaseDeviceSessionIdentity` and no RevenueCat change (cut in round 3: OneSignal is
  called first and synchronously, RevenueCat is a FIFO serial queue, only the
  Crashlytics tail is open, and the abandoned teardown's own unbind cannot take one).
  No change to the abstract `PlayStore`. No `authToastStyleFor` import from a screen
  file. No navigation to `/sign-in` for `notSignedOut`.
proposed_fix: >
  `enum SignOutOutcome { completed, recovered, unrecovered, superseded, notSignedOut }`
  from the pure, total `classifySignOut` (first match wins: the kill switch restores
  the old path; the departing user still authenticated is `notSignedOut`; a skipped
  step is `superseded`; no ceiling is `completed`; web with nothing bound is
  `completed`; otherwise a recovery, `superseded` if a new sign-in began).
  `runSignOutBounded` owns the 20 s `Future.timeout` and a 3 s recovery (a second
  release of the device identity), maps a throw to the ceiling path, and calls
  `onCeiling` BEFORE the recovery. `_performSignOut` captures the `TeardownGate` first
  and passes it to `_teardown(gate)`; `TeardownGate.skippedSteps` is written in
  production. A per-run token (`_activeRun`) guards `signOutInProgress` and the join
  slot so a first run's recovery or `finally` never lowers a second run's flag or nulls
  its slot; the slot is cleared at the ceiling. The three callers assign the outcome,
  `showSignOutNotice` for `unrecovered` and `notSignedOut` only, and go to `/sign-in`
  only `if (outcome.shouldLeaveForSignIn)`. `notSignedOut` leaves the auth state alone
  so the screen keeps its SIGN OUT button for the second tap. Two hedged strings in
  `SignOutCopy`. B's switch `disable_signout_teardown_hardening` restores the old
  outcome-less path (OI-566 removes it).
regression_test_planned: >
  test/contracts/sign_out_runner_test.dart (the classifier: one named row per rule,
  an exhaustive 192-row loop against an independently written oracle, the no-session
  and web rows, a throwing live read; the runner under fakeAsync: completed, recovered
  with `onCeiling` first, bound hit, release throws, teardown throws, superseded, web,
  survivor, spurious signedIn, the kill switch, a late error of the abandoned teardown
  reaching no zone handler),
  test/contracts/signout_outcome_behavioral_test.dart (the REAL `AuthNotifier.signOut()`
  on the C1 harness with short real ceilings: a clean sign-out; the network logout
  wedged after the session is gone -> recovered; a wedge before `auth.signOut()` ->
  notSignedOut and the late teardown still completes under a mounted provider;
  spurious same-user signedIn -> notSignedOut with the state kept; a different user ->
  superseded; B signing in during the recovery -> superseded and no release;
  unrecovered by bound and by throw; run ownership with three callers; a caller with
  no session; the kill switch; the real recovery method reaching the OneSignal
  channel), test/contracts/signout_callers_use_outcome_test.dart (a DERIVED sweep of
  every `.signOut()` call site in `lib/`, multiline-aware, that the result is assigned
  and referenced; presence pins for settings and profile; copy centralised; the notice
  helper), test/auth/confirm_email_screen_test.dart (the SIGN OUT button for every
  outcome: the notice, the navigation). Five source-grep pin files repointed (not
  loosened) to the new signatures: signout_unbinds_sdk_identity_test,
  profile_signout_routes_through_auth_notifier_test, coach_chat_cleared_at_sync_test,
  target_history_cloud_sync_test, signout_late_teardown_gate_behavioral_test; the
  OI-51 derived sweep gained a whitespace-collapsed enumeration (it missed a call split
  over lines). The code was written before the tests, so there was no red-first run: the
  protection is the mutation proof.
  MUTATION PROOF: 57 mutants, each applied once to one source file with the match count
  checked to be exactly 1, run against the test files that can see it, the original bytes
  restored (diffed against a backup tarball afterwards). FIRST PASS: 53 red, 4 survived,
  no load error. Red counts: kill switch rule dropped 2, rule 2 without its not-null term
  2, rule 2 dropped 6, rule 3 dropped 4, rules 2 and 3 swapped 4, rule 4 dropped 7, rule 5
  ignoring supersession 2, rule 5 polarity 13, rule 6 ignoring supersession 4 and inverted
  13, the ceiling using the recovery bound 1, the recovery without a bound 3 and with the
  ceiling as bound 1, bound/throw reasons swapped 2, `onCeiling` never called 2 and after
  the kill-switch return 1, the throw reason lost 1, the ceiling event dropped 4,
  `skippedAny` inverted 19, a fail-closed supersession read 1, the survivor reason always
  `survivor` 2, the recovered report text 2, a throwing teardown not mapped to the ceiling
  path 1; `skippedSteps` never written 3, the `finally` lowering the flag unconditionally
  3, `onCeiling` not clearing the slot 1, the run token never stored 16, the kill switch not
  passed 1, a phone treated as web 4, the departing uid dropped 2, supersession always false
  1, the recovery releasing nothing 4, the injected ceilings ignored 3, the state reset for
  `notSignedOut` 1, the authUid read dropped 2, the flag never raised 1, the gate captured
  after an await 1; the notice's `mounted` check 1, `unrecovered` silent 3, `notSignedOut`
  showing the other text 2, `recovered` noisy 3; `needsNotice` including recovered 1,
  `shouldLeaveForSignIn` always true 2; both copy strings claiming a result or a cause 1
  and 1; the three callers navigating on `notSignedOut` 1, 2 and 1, dropping the notice 1,
  3 and 1, settings dropping the outcome 1; `skippedSteps` as a fresh set per read 2.
  FOUR SURVIVED: `onCeiling` lowering the flag and clearing the slot without its token
  guard (A03), `whenComplete` nulling the slot unconditionally (A05), the recovery method
  doing nothing (A16: the spy overrides it, so the real one was never run), the notice not
  hiding the current SnackBar (N01: three queued notices still showed one at a time).
  SECOND ROUND: A05 got a hook counter in the run-ownership test (a third caller must JOIN
  run 2, so `clearAllData` ran once); A16 got a test through the `OneSignal` platform
  channel (the real recovery method must reach `OneSignal#logout`); N01 got a dismiss-then-
  look step (no second notice waits in the queue); each died on a re-run (1, 1, 1).
  EQUIVALENT, stated: A03. `onCeiling` runs only at the run's OWN ceiling or throw, and a
  second run can start only after the first run's ceiling (which clears the slot) or its
  completion (which runs `whenComplete`), so `_activeRun` is still the first run's token
  when `onCeiling` runs; the guard there is a belt, the `finally` and `whenComplete` guards
  carry the protection (A02 3 red, A05 now red).
  B-PASS ROUND (two fresh seats, no P0/P1): the state reset `state = idle` was the one write
  in `_performSignOut` that was NOT behind the run token, and the recovery had moved it up
  to 3 s after the ceiling, so a first run still recovering could stamp idle over a state a
  second run or a concurrent flow had left. It now writes only `if (identical(_activeRun,
  token) && outcome != notSignedOut)`. Pin: test (f) of `signout_outcome_behavioral_test.dart`
  sets a state while run 1 recovers and requires it to survive run 1's end. MUTANT M58: the
  `identical(_activeRun, token) &&` term removed (grep -c 1 on the mutated line) => test (f)
  red (1); restored and re-run green. Total 58 mutants, 54 red on the final tree, 3 killed
  by round-two tests, 1 equivalent (A03), 0 survivors. The seat's "the `onCeiling` compare can
  never be false" is the A03 argument above, agreed. A seat's suspected unused import in the
  behavioral test was refuted by `flutter analyze` on the file (no issues). The `signOutInProgress`
  flag has a second reader, `supabase_service.dart:128` (`ownSignOutRunning` of the web
  cross-tab reload): its lifetime is unchanged (lowered at the ceiling or at the finish, by the
  owning run only), so it is added to the registry readers and nothing else changes. The
  `_safe` defaults (a throwing `authUidNow` reads "signed out", a throwing `supersededNow`
  reads "not superseded") are permissive on purpose, the same fail-open choice as C1, and the
  production reads cannot realistically throw (`SupabaseService.currentUser` is null when not
  initialised, `TeardownGate` fails open itself); the runner test pins that outcome. A
  `TimeoutException` thrown by the teardown itself is labelled `reason=ceiling`, which is the
  same user-visible state; the old `StackTrace.current` in `onIncomplete` is inherited. Test
  doubles: the spy overrides `unbindSessionIdentity` and `releaseIdentityForRecovery`, so the
  real late unbind and the real recovery release never run together in a test; the real
  recovery method is reached through the OneSignal channel by its own test, and the release is
  idempotent. The sweep test also gained a tear-off scan and a one-navigation pin for settings
  and the profile caller (seat 2).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sign_out_outcome.dart, sign_out_runner.dart, sign_out_outcome_notice.dart, sign_out_copy.dart (new), auth_provider.dart, auth_session_epoch.dart, three callers; flutter analyze --no-fatal-infos on the whole project: 0 warnings, 0 errors; the C1 gate tests and the repointed pins pass." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "signout_outcome_behavioral_test (real Hive): a caller with no session, a wedge, a different user's rows untouched, the kill switch; no key or box changed." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No database, Edge Function or policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "No request shape changed. gotrue 2.27.1 read from the pub cache (gotrue_client.dart:1083-1094): signOut(scope local) removes the session synchronously and emits signedOut BEFORE the network call, so a wedged network logout leaves the session gone and a ceiling before the third step leaves it present: the two cases the classifier tells apart." }
impact_analysis: >
  Every sign-out from settings, the profile screen and the confirm-email screen now
  receives an outcome; main.dart's ownership-exception handler, the reset-password
  screen, the account deletion screen and `_ensureLocalUser`'s cross-account force
  sign-out call gotrue directly, release the identity themselves and are unchanged.
  Stated imperfections (plan section 3): (1) a 23 s worst-case wait (20 s + 3 s) with no
  progress indicator; (2) the abandoned teardown is NOT stood down, so after
  `notSignedOut` it may still finish (wipe, `auth.signOut()`, unbind) under a mounted
  shell: nothing navigates on a `signedOut` event, so the user stays on an
  authenticated-looking screen until the next navigation or a second SIGN OUT tap (that
  run finds no session and ends `completed`); the hedged copy is true under every
  future; (3) the survivor window (authenticated, boxes partly cleared, the flag lowered
  at the ceiling) is today's behaviour, the `/onboarding` misroute window of 2026-08-05
  is NOT claimed closed; (4) a same-user sign-in during the wait (a second web tab) is
  indistinguishable from a spurious `signedIn` and reads `notSignedOut`; (5) a release
  already inside a platform channel, or its tail after the 3 s bound, can land after a
  new sign-in; (6) `recovered` means the release was ATTEMPTED within the bound: every
  SDK failure inside `releaseDeviceSessionIdentity` is swallowed; the RevenueCat step runs
  through a serial queue with its own 30 s timeout, so a hung `identify` ahead of it can
  read `unrecovered` although the queued release later runs; (7) web nothing is bound, so
  a web ceiling is `completed` with no notice; (8) with B's switch ON the caller is again
  told `completed` after a ceiling: the switch hides exactly this bug (OI-566 removes it).
  The cause of any ceiling other than the two-tab web delete is still not established.
---

# A sign-out tells its caller what actually happened

## Writer / reader map

See the front matter. The single writer of the outcome is `AuthNotifier._performSignOut`
(`auth_provider.dart`), which owns the `TeardownGate` captured before any await and calls
`runSignOutBounded`; the readers are the three callers and, for the flag, the router
(`app_router.dart:848`, authenticated branch only). The decision is
`classifySignOut` in `lib/features/auth/services/sign_out_runner.dart`; the table is
plan section 2.3 of `docs/plans/oi208-signout-outcome.md`.

## What is true afterwards, and why the signal is the session

gotrue removes the session only INSIDE `auth.signOut()`, which is the THIRD step of the
teardown. So the same ceiling means two different things. At the network call the session
is gone and only the device identity may be left bound: a bounded second release is the
whole job. Before the third step (a push, `clearAllData`, the wipe waiting on the session
lock) the user is still signed in: the caller must not navigate to `/sign-in` and the
words must not claim a sign-out. The classifier reads the live session (through
`AuthSessionEpoch.authUid()`, the C1 seam) and the gate's skipped steps, never the exception
path. This corrects the C1 plan, which said a signed-in survivor was nearly unreachable.

## Plan history (what was cut and why)

Four review rounds (`docs/plan-reviews/oi208-signout-outcome.md`). Round 1: one P0 (five
source-grep pins on the changed signatures) and five P1 (the gate was a local variable the
recovery could not reach, the survivor case, the web case, the release TOCTOU). Round 2:
three P1 new in v2 (a notice that could lie, no run ownership for the two statics, an
incomplete pin sweep). Round 3 found the stand-down flag incomplete and worse than C1 alone
and applied the unit-size rule that the plan had pre-committed to: the flag, the
`stillCurrent` threading and the RevenueCat change were removed rather than patched.
Round 4 converged with seven small points, all folded.

## Not established

Which trigger produced the 28 November iPhone run (`success` plus about 30 `Box not found`
rows): `c4e7a9` names a restore whose last check lands inside the wipe window (not ruled
out) and the late teardown (closed as a possibility by C1). Nothing here changes that.

## Left open

OI-526, OI-208 and OI-540 stay OPEN for the founder's bunched device checks (a two-tab and
an iPhone sign-out with a restore running, a clean web console, a slow sign-out, the notice
read on a phone); the closure ledger `docs/audit/oi526-teardown-gaps.closure.yaml` records
that as a `blocked_on_user` row. OI-566 removes the kill switch after them.
