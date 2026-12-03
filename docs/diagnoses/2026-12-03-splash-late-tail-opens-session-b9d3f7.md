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
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_navigateNext: records _routedToGate from the destination it passes to context.go", line: 446 }
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_runDeferredInit: the session-opening steps pushSnapshot .. pruneOld (the unawaited pushSnapshot is the first)", line: 319 }
  - { file: lib/core/services/hive_user_session.dart, method: ensureOpenedForCurrentSession (sets the owner through openForUser), line: 213 }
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
  start; refreshFromSupabase also runs after a restore (sync_service.dart:2370
  and :2621); the PRO phase advance also runs post-restore
  (ensureProPhaseAfterRestore, day_rollover_service.dart:234); rank evaluation
  also runs at rollover and after a workout. The resync migrator and rank
  evaluation are the two SILENT openers (each calls
  ensureOpenedForCurrentSession itself, scheduled_workouts_resync_migrator.dart:60
  and rank_service.dart:86, and neither logs), so they sit inside the guarded
  block; SyncQueue.drain and pruneOld open no session but belong to the block.
  Accepted: an authenticated user routed to /restoring whose splash unmounted at
  12 s (a slow seed after a fast start) still runs the whole tail late (the
  OI-542 behaviour). Accepted residual (B-pass seat A, P2): a SIGNED-IN user whose
  splash was unmounted by another navigation BEFORE _navigateNext ran
  (_routedToGate stays null, mounted false: a warm /confirm?token_hash= link, a
  web Back in the 3-12 s window) is treated as parked, so the tail's session
  steps are skipped for that cold start too. That user is not stranded: with the
  owner null and authenticated the router's belt (shouldGateOnSessionOpen,
  app_router.dart:817) sends them to /restoring on their next gated navigation,
  which opens the session; only the boot-only steps wait for the next cold
  start, the same cost as the parked user. Narrowing it needs the location the
  splash was unmounted for, which the splash does not have. Every skip emits one
  LOW event, splash_late_tail_skipped (routedToGate and mounted in the message),
  so the real frequency of both cases is readable from client_errors.
regression_test_planned: >
  test/auth/splash_late_tail_session_guard_test.dart (the real splash in a
  private GoRouter, the start held past 12 s: A held start released signed in
  with no owner: owner stays null, only seedIfNeeded ran, a later /home ends at
  /restoring; B mounted: all six steps run; C slow seed after a fast start:
  routes to /restoring and the tail runs; C-admin the same with the next
  parameter; C-reset recovery routes to /reset and the tail is skipped; C2 owner
  already open: runs; C3 splash unmounted by another navigation: skipped; A-next
  the A flow from /splash?next= while signed out: skipped; A-seed a recovery user
  already signed in with the seed held past 12 s: skipped; D the
  kill switch engaged: the owner opens and the later navigation lands on
  /onboarding), test/auth/splash_late_tail_decider_test.dart (the 24-row
  decider table, named rows, the getter on an unreadable box, the source shape).
  RED BEFORE THE FIX: on the unchanged tail case A printed a log of all six
  steps with the owner open (DIAG); the if (true) mutant M12 is that unchanged
  behaviour and reddens A, C-reset, C3 and two source pins.
  MUTATIONS (18, final tree, both test files in one run per mutant, red sets
  READ FROM THE RUN BY TEST NAME, not inferred): each applied (diff lines
  counted), none a compile or load error, the file restored and compared with
  cmp after every run. M1 decider forced true: A, C-reset, C3, the 24-row table
  and the named rows (5). M2 ownerOpen term dropped: C2 and the table (2). M3
  routedToGate == true dropped: C, C-admin, the table and the named rows (4).
  M4 (routedToGate == null && mounted) without mounted: C3 and the table (2).
  M5 flag recorded inverted: A, C, C-admin, C-reset (4). M6 startsWith replaced
  by ==: C-admin and the _navigateNext source pin (2). M7 /reset mapped as gate:
  C-reset (1). M8 guard switch inverted: A, C-reset, C3, D and the enabled
  argument pin (5). M9 getter inverted: A, C-reset, C3, D (4). M10 mounted passed
  as true: C3 (1). M11 routedToGate passed as null: C, C-admin (2). M12 if (true)
  in place of the guard: A, C-reset, C3, the every-step-inside pin and the
  called-once pin (5). M13 ownerOpen inverted: A, C-reset, C2, C3 (4). M14 the
  old switch ignored in enabled: the enabled argument pin (1). Added by the
  B-pass: M15 rank evaluation hoisted above the if: A, C-reset, C3 and the
  every-step-inside pin (4); M16 the resync migrator hoisted the same way: the
  same four; M17 the skip event removed: A, C-reset, C3 (3); M18 the skip event
  emitted on every run: B, C, C-admin, D (4). B-pass P1 behind M15 and M16: A,
  C-reset and C3 read owner == null at the instant the skip line printed, and
  the two silent openers finish only after real I/O, so the committed test
  stayed GREEN under M15 (run against it); each case now waits for real I/O
  (settleRealIo) before asserting. A fresh mutation seat (B-pass seat C, 53
  runs on head 832ae5d3, none a compile error) found three mutants that stayed
  GREEN and one margin: P1 the decider moved above the seed (a recovery user
  already signed in, the seed held past 12 s, was decided as "mounted, not
  routed"); R2 `|| widget.next != null` on the recorded flag (a signed-out cold
  load of /splash?next= parks on /sign-in but counted as the gate); R3b
  `_routedToGate = SupabaseService.instance.isAuthenticated` beside an unused
  `startsWith('/restoring')` that satisfies the text pin; and the wall-time wait
  was only 2.5x deep (all three negative cases red down to 12 of 30 loops, A the
  first to go silent at 11). Fixed: case A-seed (recovery, already signed in,
  seed held; red under P1 and R3b), case A-next (red under R2), and a
  deterministic witness (the harness counts calls of
  ensureOpenedForCurrentSession through its uid resolver, which it reads
  synchronously on entry, hive_user_session.dart:217, so a count of zero means
  no opener even started, at any wait length). Re-run on the strengthened tests
  and read by name: P1 red in A-seed only; R2 red in A-next only; R3b red in
  A-seed only; with the wait cut to ONE loop the rank hoist, the migrator hoist
  and an alias without parentheses (`final f = RankService.instance
  .evaluateAndPromote; f();`, which the text pin does not see) each redden A,
  A-next, A-seed, C-reset and C3 (the first two also the every-step-inside pin);
  X4 the health sync moved inside the block reddens the new stay-outside pin.
  Not caught by any pin and left to behaviour: a helper defined past
  _autoGenerateNextPhaseForPro and called from outside the block (the counter
  catches it), and two behaviour-neutral refactors the pins reject (a step moved
  into a helper called from inside the block; an equivalent spelling of the
  startsWith test). Not mutated: moving the decider after
  evaluateEntitlementAtBoot (no case builds that shape; the single call before
  pushSnapshot is pinned by the source pin).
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
