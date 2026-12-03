---
bug_id: e2f6b9
date: 2026-12-02
batch: oi545-web-start
status: fixed
blast_radius: account
symptom: >
  OI-542, seen 2026-11-30 in a local run of the built web app with every
  Supabase host blocked: "[Splash] deferred init exceeded 12s - navigating
  anyway" at 15.8 s, then "[Splash] deferred init error: Bad state: Using
  "ref" when a widget is about to or has been unmounted is unsafe" at 18.6 s.
  The splash navigates at the 12 s ceiling and unmounts while _runDeferredInit
  keeps running; its next ref.read throws and .catchError only prints, so
  first-launch seeding, the snapshot push, the first sync, the boot entitlement
  check and the PRO phase advance are skipped on a slow start. Reproduced here
  by the new test on the unchanged code: the log read "deferred init error: This
  widget has been unmounted" and the shared call log stayed empty.
concept: >
  A ConsumerStatefulWidget's ref throws on every read once the widget is
  unmounted. _runDeferredInit read six providers through ref after an await
  (:160 seed, :189 and :203 sync, :232 and :238 subscription, and the phase
  advance through advanceProPhaseIfExpired(ref)), so any start slower than the
  12 s ceiling skipped everything after the first read.
sot_registry_entry: splash_late_init_container_reads
writers:
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_initAndNavigate: captures the kill switch before _runDeferredInit; initState captures the container", line: 203 }
readers:
  - { file: lib/features/auth/screens/splash_screen.dart, method: "_runDeferredInit: the five _read(...) calls, and _autoGenerateNextPhaseForPro", line: 231 }
  - { file: lib/shared/services/pro_phase_advance.dart, method: "advanceProPhaseIfExpiredIn: the three provider reads of the advance, through the container", line: 195 }
hive_key_prefix: "none (configBox['disable_splash_container_reads'] is a kill switch)"
hive_key_formula: "constant"
sync_methods: "pushSnapshot, checkAndSync (called by the splash tail, unchanged)"
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/auth/splash_late_init_container_test.dart
related_bugs: [c4b8d2, a1f9c4, 7ad0c7, dc52a4, d7a2e4]
recurrence: >
  Same class as c4b8d2 (an Edit Profile save outlives its screen: capture the
  ProviderContainer before the first await, make every later provider call
  through it) and a1f9c4 (the 12 s ceiling that creates the late tail). 7ad0c7
  and dc52a4 are the splash's earlier fixes for what its tail may touch before
  the Hive session opens. A grep of docs/diagnoses on 2026-12-02 for "unmounted",
  "ref" and splash found no earlier record of the splash tail itself.
ist_handling: not_applicable. No date key is read or written.
cross_account_guard: >
  The late tail can now run on after a sign-out or account switch that happened
  while the start was slow. Checked: evaluateEntitlementAtBoot and the advance
  open the session for the CURRENT account (ensureOpenedForCurrentSession; the
  advance returns false on a null uid); checkAndSync runs its own
  _ensureSessionOpen and says it overlaps the restore (sync_service.dart:1143);
  planWindowPinnedByAdvance pins a restore against the advance; checkAndSync's
  restore and sync legs carry ownerChangedSince guards, but pushSnapshotNow does
  NOT (it checks the owner only before mirroring the response: a swap between
  its compile and its send posts A's snapshot under B's token, a window that
  exists for every caller and is OI-564). The splash advance has no expectedUid
  (only the ensure path passes one): a late run under a swapped account acts on
  the account open NOW, the same one the fast path acts on. B-pass finding
  (OI-563): the late tail opens the Hive session while the user is parked on
  /sign-in, which the dead ref used to prevent by accident; a later address-bar
  navigation on an EMPTY local store then skips the /restoring gate. Narrow
  reach (a start past 12 s, a saved sign-in, no local onboarding flag). Fixed by
  OI-563 (diagnose b9d3f7): the late tail now skips its session-opening steps
  when the splash routed away from /restoring and no owner is open, so the
  parked user opens no session and a later navigation ends at /restoring.
provider_invalidations: none.
telemetry_op_types: none new (splash_auto_advance_phase is the existing sink).
forbidden_patterns_checked: >
  ref.read after an await in _runDeferredInit (a pin and the five mutants). A
  second copy of the advance lock-and-bootstrap body: there is one private
  _advanceBootstrapped and both entries call it (the slice pin and two mutants).
  A @visibleForTesting getter used across libraries: splashContainerReadsEnabled
  is declared on SplashScreen, the library that uses it. A provider built earlier
  than before: the reads stay at the same statements in the same order.
proposed_fix: >
  splash_screen.dart keeps _runDeferredInit() and _initAndNavigate() (their
  signature text is pinned by splash_no_userbox_touch_test). New: a late final
  ProviderContainer _container assigned in initState from
  ProviderScope.containerOf(context, listen: false) (legal there; the root
  container outlives the widget; the c4b8d2 pattern), a plain bool
  _lateInitDisabled set at the top of _initAndNavigate BEFORE _runDeferredInit is
  invoked, and T _read<T>(Provider<T> p) that reads the container, or ref when the
  switch is engaged. The five reads use _read. pro_phase_advance.dart: one private
  _advanceBootstrapped(run) holding the lock (ifBusy false) and the session
  bootstrap, the WidgetRef entry unchanged in signature and behaviour, and a new
  advanceProPhaseIfExpiredIn(ProviderContainer) for the splash; the splash calls
  it, or the old ref entry when the switch is engaged. Kill switch
  configBox['disable_splash_container_reads'] (SplashScreen
  .splashContainerReadsEnabled, unreadable = enabled; debug build only, OI-95);
  removal OI-561. A late splash seedIfNeeded can overlap another caller's: read
  in review and pinned by seed_overlap_behavioral_test.dart (putAll is keyed and
  idempotent, the prune deletes only retired ids minus shipped ids, community
  rows are never touched; no guard is added to a path five other callers use).
regression_test_planned: >
  test/auth/splash_late_init_container_test.dart (the real splash in a private
  GoRouter, the start held past 12 s then released: the shared log is exactly
  seedIfNeeded, pushSnapshot, checkAndSync, evaluateEntitlementAtBoot,
  refreshFromSupabase, advance:isPro, each once, and the user stays on /sign-in;
  with the kill switch engaged the log stays empty),
  test/contracts/advance_pro_phase_in_container_behavioral_test.dart (the advance
  with a plain ProviderContainer and no WidgetRef, the lock released, a null uid
  refuses before any read, a second call while the lock is held is refused),
  test/contracts/seed_overlap_behavioral_test.dart (two concurrent
  seedIfNeeded on an upgrade-needed box end in one state). RED BEFORE THE FIX:
  with the seams in place and the reads still on ref, case A failed with an empty
  log (Actual: []) and the printed "deferred init error: This widget has been
  unmounted". MUTATIONS: each of the five reads put back on ref.read, one at a
  time (1 test each, case A); the advance arm back on advanceProPhaseIfExpired(ref)
  (3: case A, and the two repointed source pins); the switch read inverted (2);
  the splash getter inverted (3); _advanceBootstrapped without the bootstrap
  (2), without the lock (2), without the uid check (1); the two entries no longer
  sharing one body (1: the slice pin); the seed prune deleted (1) and the seed
  putAll deleted (1). All red; the failing test name was read for each. The
  `.difference(shipped)` mutant of the plan was dropped: it changes nothing with
  the real bundle (library_seed_prune_behavioral_test covers it).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "splash_screen.dart, pro_phase_advance.dart; flutter analyze --no-fatal-infos on the whole project before commit." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The harness opens the user session once in setUp so the advance's ensureOpenedForCurrentSession does no file I/O; the migrator's done flag is preset so its awaited Hive put does not run in the fake zone." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Traced the splash tail end to end in the test: held start, 12 s ceiling, navigation, release, then every late step through the container in order." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server, schema, Edge Function or migration change." }
impact_analysis: >
  A start slower than 12 s (a cold backend, a bad network) no longer skips
  first-launch seeding, the snapshot push, the first sync, the boot entitlement
  check or the PRO phase advance: they run late, while the user is already on
  /restoring, /sign-in or Home, possibly across a sign-out. That is new
  behaviour on a slow start (before, they threw and were skipped) and is the
  interleaving the cross_account_guard field lists. The fast path is unchanged.
  The switch is device-local, no field lever: a field rollback is a revert.
---

# The splash's late init read its services through a dead ref

## Not established

Which of the six reads threw first in the 2026-11-30 run, and whether a real
slow network skips first-launch seeding on a phone. The fix does not depend on
either: all six read the same way.

## Plan and reviews

`docs/plans/oi545-web-start.md` (shared with OI-545, diagnose `a5d3c8`).

## B-pass folds (two fresh seats, `docs/reviews/oi545-web-start-bpass.md`)

The deferred-init error sink now also records `splash_deferred_init` to telemetry (a release build printed nothing);
`withPhaseAdvanceLock`'s `finally` no longer completes a completer the test seam already completed; the two source
pins on the advance ternary match the whole ternary with its polarity (a first, unanchored regex let a polarity swap
survive; anchored, the mutant is red); the splash's auth-invalidation exemption is held to its reason by a test.
Filed, not fixed here: OI-563 (the late tail opens the session of a user parked on `/sign-in`, a design choice with
two fixes) and OI-564 (`pushSnapshotNow` has no owner check between compile and send; pre-existing, every caller).
