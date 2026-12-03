---
bug_id: b9d3f7
date: 2026-12-03
batch: oi563-late-tail-session
status: fixed
blast_radius: account
symptom: >
  OI-563 (B-pass finding of the OI-542 fix, read from the code): after a start
  slower than the 12 s ceiling the splash sends a signed-out user to /sign-in
  and unmounts while _runDeferredInit keeps running. When the start finally
  answers with a saved sign-in, the tail's steps (pushSnapshot, the resync
  migrator, checkAndSync, rank, evaluateEntitlementAtBoot, refreshFromSupabase,
  the phase advance) open the Hive session for the user parked on /sign-in. A
  later address-bar or Back navigation to a gated address then finds the owner
  open, so shouldGateOnSessionOpen is false, the redirect reads the EMPTY
  onboarding_completed flag and returns /onboarding. Before OI-542 the tail died
  at its first ref.read, so the session stayed unopened by accident. Reproduced
  here by the new test on the unchanged tail: the owner is open after the
  release and the later navigation to /home ends at /onboarding (case D, the
  kill switch engaged, is the same behaviour).
concept: >
  The Hive session owner is opened by whoever calls
  ensureOpenedForCurrentSession first. The router's gate (/restoring) is only
  a gate while the owner is closed, so a background caller that opens it for a
  user the splash did not send to /restoring removes the gate. The splash tail
  is such a caller once it can run after the splash left.
sot_registry_entry: splash_late_init_container_reads
writers:
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_navigateNext: records _routedToGate from the destination it passes to context.go", line: 440 }
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_runDeferredInit: the session-opening steps pushSnapshot .. pruneOld (the unawaited pushSnapshot is the first)", line: 312 }
  - { file: lib/core/services/hive_user_session.dart, method: ensureOpenedForCurrentSession (sets the owner through openForUser), line: 199 }
readers:
  - { file: lib/core/router/app_router.dart, method: "_authRedirect: shouldGateOnSessionOpen (call), then MigratedKey.readWithDefault('onboarding_completed')", line: 817 }
  - { file: lib/core/router/app_router.dart, method: postSessionRedirect (returns /onboarding for an unflagged owner-open user), line: 899 }
hive_key_prefix: "none (configBox['disable_late_tail_session_guard'] is a kill switch)"
hive_key_formula: "constant"
sync_methods: "pushSnapshot, checkAndSync (the splash tail's calls, now inside the guarded block)"
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/auth/splash_late_tail_session_guard_test.dart
related_bugs: [e2f6b9, b8e3f1, c2e9f4, 1bfeed, a3f6d9, a1f9c4, c4b8d2, 7ad0c7, dc52a4]
recurrence: >
  A fourth route into the c2e9f4 / 1bfeed / a3f6d9 class (an EMPTY local
  onboarding flag read as "not onboarded"; b8e3f1 is the owner-null gate that
  keeps it away from the redirect). Created by e2f6b9 (the tail now outlives
  the splash), which is why it was found by that batch's B-pass. A grep of
  docs/diagnoses on 2026-12-03 for ensureOpenedForCurrentSession and /sign-in
  found no earlier record of a background caller opening the session for a
  parked user.
ist_handling: not_applicable. No date key is read or written.
cross_account_guard: >
  After the change the late tail on a splash that routed to /sign-in (or
  /reset) with no owner open opens NOTHING. A later sign-in, as the same
  account or another, goes through the normal sign-in flow (_ensureLocalUser,
  then /restoring), which opens the session itself. The OI-564 window
  (pushSnapshotNow compiles A's snapshot and sends it under B's token) loses
  its late-tail instance, because pushSnapshot no longer fires from a parked
  splash; the general window stays OI-564. A skipped tail cannot act on a
  swapped account, so the interleavings listed in e2f6b9 shrink and nothing new
  is added. Unchanged on purpose: a splash routed to /restoring (a slow seed
  after a fast start) and a still-mounted splash run the whole tail, and so does
  a tail started while an owner is open.
provider_invalidations: none.
telemetry_op_types: none new. The skip prints one debugPrint line and writes no telemetry.
forbidden_patterns_checked: >
  A second call of lateTailMayOpenSession and a session-opening step outside the
  if (mayOpenSession) block (the decider source pins). ref.read after an await
  in _runDeferredInit (unchanged, e2f6b9's pins). A second SplashScreen
  .destinationFor call in _navigateNext (splash_destination_test still pins the
  one call with its arguments). Any new Provider< text in splash_screen.dart
  (auth_invalidation_contract_test counts it).
proposed_fix: >
  splash_screen.dart: a private bool? _routedToGate set in _navigateNext from
  the destination it passes to context.go (destination.startsWith('/restoring'),
  so /restoring?next=%2Fadmin counts; /sign-in and /reset are false; never
  routed stays null). A pure SplashScreen.lateTailMayOpenSession({enabled,
  mounted, routedToGate, ownerOpen}) = !enabled || ownerOpen || routedToGate ==
  true || (routedToGate == null && mounted), called ONCE in _runDeferredInit
  after the seed and the health sync and before pushSnapshot, with enabled =
  !_lateInitDisabled && SplashScreen.lateTailGuardEnabled and mounted read once
  into the call. The session-opening steps (pushSnapshot through pruneOld) are
  wrapped in if (mayOpenSession) { ... } verbatim; the seed, warmConnection,
  the health sync, OneSignal and the inbox init stay outside it. A skip prints
  "[Splash] late tail skipped session steps". Kill switch
  configBox['disable_late_tail_session_guard'] (SplashScreen.lateTailGuardEnabled,
  unreadable = enabled; debug build only, OI-95); engaged = the OI-542 tail
  verbatim; disable_splash_container_reads wins when both are set; removal is
  OI-561 (extended to three switches). supabase_service.dart: one
  @visibleForTesting markInitializedForTest (sets _initialized; resetForTest
  clears it) so a VM test can hold a start and release it signed in. Rejected:
  routing the parked user to /restoring on a late completion (moves the user
  unasked, needs the router and a location check, can pull away a user typing
  credentials). Cost table, for the parked user only (the same steps ran
  late only since OI-542): evaluateEntitlementAtBoot (its only caller is the
  splash) waits for the next cold start, also if the user signs in right after
  on this launch; checkAndSync with the launch sweep, pushSnapshotNow and the
  health sync it carries (only the splash calls it) waits for the next cold
  start; refreshFromSupabase also runs after a restore (sync_service.dart:2269
  and :2520); the PRO phase advance also runs post-restore
  (ensureProPhaseAfterRestore, day_rollover_service.dart:234); rank evaluation
  also runs at rollover and after a workout; the resync migrator, SyncQueue.drain
  and pruneOld are no-ops without an owner. Accepted: an authenticated user routed
  to /restoring whose splash unmounted at 12 s (a slow seed after a fast start)
  still runs the whole tail late (the OI-542 behaviour).
regression_test_planned: >
  test/auth/splash_late_tail_session_guard_test.dart (the real splash in a
  private GoRouter, the start held past 12 s: A held start released signed in
  with no owner: owner stays null, only seedIfNeeded ran, a later /home ends at
  /restoring; B mounted: all six steps run; C slow seed after a fast start:
  routes to /restoring and the tail runs; C-admin the same with the next
  parameter; C-reset recovery routes to /reset and the tail is skipped; C2 owner
  already open: runs; C3 splash unmounted by another navigation: skipped; D the
  kill switch engaged: the owner opens and the later navigation lands on
  /onboarding), test/auth/splash_late_tail_decider_test.dart (the 24-row
  decider table, named rows, the getter on an unreadable box, the source shape).
  RED BEFORE THE FIX: on the unchanged tail case A printed a log of all six
  steps with the owner open (DIAG), and the if (true) mutant reddens A and C.
  MUTATIONS, each applied (diff line counted) and the file restored (cmp) after
  every run, all red: M1 decider forced true (4 tests: A, C and 2 table tests);
  M2 ownerOpen term dropped (C2 and the table); M3 routedToGate == true dropped
  (C and the table, 3 tests); M4 (routedToGate == null && mounted) without
  mounted (B and the table); M5 flag recorded inverted (A, C); M6 startsWith
  replaced by == (C-admin and a source pin); M7 /reset mapped as gate (C-reset);
  M8 guard switch inverted (A, C, D and a source pin); M9 getter inverted (A, C,
  D); M10 mounted passed as true (C3); M11 routedToGate passed as null (C); M12
  if (true) in place of the guard (A, C and a source pin); M13 ownerOpen
  inverted (A, C2); M14 the old switch ignored in enabled (a source pin). Not
  mutated: moving the decider after evaluateEntitlementAtBoot (no case builds
  that shape; the single call before pushSnapshot is pinned by the source pin).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "splash_screen.dart, supabase_service.dart (one test seam); whole-project flutter analyze --no-fatal-infos before commit." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The tests open and close the real Hive session (openForUser, closeAll); case A reads HiveUserSession.currentOwnerFullId after the release, case D reads the empty onboarding_completed through the real router redirect." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Traced the held start, the 12 s ceiling, the release with a saved sign-in, the skipped tail and the later /home navigation to /restoring in the real splash and the real redirect." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server, schema, Edge Function or migration change." }
impact_analysis: >
  A start slower than 12 s that ends in a saved sign-in, for a user the splash
  parked on /sign-in or /reset, no longer opens the Hive session in the
  background, so the /restoring gate still applies to the next gated
  navigation (a cleared-site-data or new-profile account no longer lands on
  onboarding). The boot entitlement check, the launch sync and snapshot, and the
  first rank pass wait for the next cold start for that user (they did not run
  late before OI-542 either). The fast path, a still-mounted splash, a user
  routed to /restoring and an already-open owner are unchanged (mirror cases B,
  C, C-admin, C2). The switch is device-local, no field lever: a field rollback
  is a revert.
---

# The splash's late init tail opened the Hive session of a user parked on /sign-in

## Not established

Whether any real user hit it: it needs a start past 12 s, a saved sign-in, an
empty local store and an address-bar or Back navigation, and the founder's
accounts are testing accounts. The device check (a slow start on an empty store)
is on OI-561's blocked-on list.

## Plan and reviews

`docs/plans/oi563-late-tail-session.md`, record
`docs/plan-reviews/oi563-late-tail-session.md` (three context-blind rounds:
6 P1 on v1, 1 P1 on v2, converged on v3). The two findings that changed the
design: a skip keyed on `mounted` alone would skip a user routed to /restoring
after a slow seed (the 12 s ceiling wraps the whole awaited tail), and a splash
that never routed (unmounted by another navigation) must be skipped too.
