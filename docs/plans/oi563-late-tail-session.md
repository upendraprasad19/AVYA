# Plan: OI-563, the splash's late init tail opens the Hive session of a user parked on /sign-in

Base: `main` at `ed2d7a8a5`. Branch/worktree: `oi563-late-tail-session`.
Tier: L (auth: `splash_screen.dart`, plus a test seam in `supabase_service.dart`); blast radius account
(`docs/blast_radius.yaml:437`, `lib/features/auth/**`). `sync_service.dart`, `hive_user_session.dart` and `app_router.dart`
are NOT touched, so catastrophic is not implicated.
Client only: no server, schema or Edge Function change. Execution mode (decided now): inline, one worktree, fresh Sonnet reviewers.
Status: v3 (round 1 on v1: seat A 2 P1 + 2 P2, seat B 4 P1 + 7 P2, both NOT CONVERGED; round 2 on v2: seat C 0 P1 + 1 P2
+ cost-table fixes, seat D 1 P1 + 6 P2, both NOT CONVERGED; the design held, round 2 changed one formula term and the
test specification). Awaiting round 3 (convergence seat).

## 0.1 Round 2 changes (v2 -> v3)
- Decider formula (C P2-1): `routedToGate == null` (the splash unmounted without `_navigateNext`, e.g. an address-bar
  navigation on web during the splash) was run-by-default, which is the OI-563 bug through another door; and `mounted`
  can read true for one frame after `_routedToGate = false`. Now: run = `!enabled || ownerOpen || routedToGate == true ||
  (routedToGate == null && mounted)`; skip otherwise. `mounted` is read once into a local at the decision point
  (`State.mounted` is a plain getter, safe after dispose).
- Cost table (C P2-2): `checkAndSync`'s only caller is the splash, so it, with the launch sweep, `pushSnapshotNow` and
  the health sync it carries, waits for the next COLD start (no foreground re-run); `refreshFromSupabase`'s replacement is
  the restore path (`sync_service.dart:2269/2520`), not `auth_session_bootstrapper.dart:1134` (`hydrateFromCloud`, which Google OAuth never reaches).
  `SyncState` / `SyncQueue.drain` cannot fire on `/sign-in` (`syncStateProvider` is watched only by `sync_banner.dart`,
  inside `home_screen.dart:288` and `profile_content.dart:92`): open point 2 closed.
- Test specification (D P1-1, P2-1..P2-7, P3): the drain, a deterministic decision signal, the teardown order, the held
  seed, client cleanup, the mutant list, mapping cases, the source-pin list, the diagnose fields. See section 6 and 7.

## 0. Round 1 changes (what moved and why)
- Skip condition narrowed (A P1-1, B P2-1): v1 skipped whenever the splash was unmounted with no owner. The 12 s
  ceiling wraps the WHOLE awaited tail (`guardedInit.timeout`, `splash_screen.dart:160-175`: start, recovery
  `setSession`, `seedIfNeeded`, health sync, `evaluateEntitlementAtBoot`), so a slow seed after a fast start
  unmounts the splash for a user routed to `/restoring`; v1 would have skipped that user's session steps by timing.
  v2 skips only when the splash ROUTED AWAY FROM THE GATE (it navigated somewhere other than `/restoring`).
- Dead wipe term and case E dropped (A P2-1, B P1-3): `ensureOpenedForCurrentSession` already returns null during a
  wipe (`hive_user_session.dart:202`) and the wipe clears the owner first (`:630-632`), so the term could not matter.
- New test seam in `supabase_service.dart` (A P1-2, B P1-1): `isAuthenticated`/`currentUser` are false unless the
  private `_initialized` is true (`supabase_service.dart:152-170`), set only in `_doInitialize` (`:97`).
- Red-before-fix needs a real-time drain (B P1-2): fakes never open the session; only the real migrator and the real
  advance do, and `openForUser` file I/O never completes under `pump()`.
- The cost statement corrected (B P1-4): see section 3.
- Placement (B P2-2): the skipped steps are wrapped in an `if`, OneSignal / inbox init stay outside it.

## 1. What is wrong, with writers and readers
Source: OI-563 (`docs/audit/open_issues.md:7253`), diagnose `e2f6b9` (`cross_account_guard` field), PR #389 B-pass.
- **Writer of "owner open":** `HiveUserSession.ensureOpenedForCurrentSession()` (`hive_user_session.dart:199`) ->
  `openForUser`. Tail steps that call it: `SyncService.pushSnapshot` (`sync_service.dart:1310` via `_ensureSessionOpen`
  `:650`), `ScheduledWorkoutsResyncMigrator.runIfNeeded` (`:60`), `SyncService.checkAndSync` (`:1067`),
  `RankService.evaluateAndPromote` (`rank_service.dart:86`; returns first when `currentUser == null`, `:78`),
  `SubscriptionService.evaluateEntitlementAtBoot` (`subscription_service.dart:593`, the first AWAITED one),
  `refreshFromSupabase` (`:893`), `advanceProPhaseIfExpiredIn` (`pro_phase_advance.dart:183`). The first
  session-opening call in source order is the UNAWAITED `pushSnapshot` (`splash_screen.dart:254`).
- **Reader:** `AppRouter._authRedirect` (`app_router.dart:737`): `!isAuthenticated` returns `/sign-in` at `:801-802`; then
  `shouldGateOnSessionOpen` (`:649`, call `:817`) is false once the owner is open, so the tree reads
  `MigratedKey.readWithDefault('onboarding_completed', false)` (`:842`), an empty store reads false and
  `postSessionRedirect` returns `/onboarding` (`:910-911`). With the owner closed the gate returns `/restoring`
  (`restoringRedirectFor`, `:831`). The router has no `refreshListenable`.
- **Other openers checked (A):** `sign_in_screen.dart` has none (it navigates to `/restoring` after a sign-in,
  `:229`); `auth_provider._ensureLocalUser` runs only on a sign-in action; `guarded_box.dart` only wraps open boxes.
  Not verified by A, to be closed in round 2: whether `SyncState` (`sync_state_provider.dart:184/204`) fires
  `SyncQueue.drain()` outside the shell.
- **Sequence:** start slower than 12 s while `isAuthenticated` is false -> splash navigates to `/sign-in` and unmounts
  -> the start answers with a saved sign-in -> the tail runs through `_container` and opens the session -> a later
  address-bar / Back navigation to a gated address skips `/restoring`. Before OI-542 the tail died at its first
  `ref.read`, so the session stayed closed by accident.
- **Reach (OI text):** start >12 s AND saved sign-in AND an empty local store AND an address-bar/Back navigation.

## 2. History (grep at build time; listed so reviewers can check)
`b8e3f1` (owner-null authenticated -> `/restoring`: the gate this bug skips), `c2e9f4` / `1bfeed` / `a3f6d9` (the
empty-flag-read-as-not-onboarded misroute class: a fourth route into it; `recurrence:` field), `e2f6b9` (creates the
tail's reach), `c4b8d2`, `a1f9c4`, `7ad0c7`, `dc52a4`, `d5c1b8`. Value-semantics sweep done in round 1: no test or
`lib/` reader assumes "owner open implies /restoring or onboarding was visited" (A listed the `currentOwnerFullId`
readers: `migrated_key.dart`, `subscription_service.dart`, `pro_phase_advance.dart:373`, `day_rollover_service.dart`,
`target_history_service.dart`, `induction_service.dart`, others); tests naming the splash tail:
`splash_late_init_container_test`, `splash_no_userbox_touch_test`, `splash_post_auth_session_gate_test`,
`cold_start_redirect_*`. Source pins that must stay green and are listed for the build (B P2-7):
`splash_no_userbox_touch_test` (signature text of `_runDeferredInit`, a 4000-char window),
`splash_post_auth_session_gate_test:105-125` (the `_lateInitDisabled ? ... : advanceProPhaseIfExpiredIn(_container)`
ternary), `sync_queue_auto_drain_test` (`SyncQueue.instance.drain()` present, no `force: true`),
`pro_phase_expiry_surface_test`, `auth_invalidation_contract_test:115-160` (no new `Provider<` text),
`boot_onboarding_hive_first_test` (`_runDeferredInit(` present).

## 3. Options and the honest cost
- **(a) Route the parked user to `/restoring` on a late completion:** moves the user unasked, needs router access and
  a location check, can pull away a user typing credentials (router has no auth listener). REJECTED (both seats agree (b) is better).
- **(b) Selected: skip the session-opening tail steps when the splash routed away from the gate and no owner is open.**
  Satisfies the OI's "done when" (the later navigation ends at `/restoring`, test below).
- **Cost, stated plainly (B P1-4):** pre-OI-542 these steps never ran late either, so (b) is a rollback to that state
  on exactly the affected path. For a user parked on `/sign-in` the skipped steps are:
  `evaluateEntitlementAtBoot` (the OI-44 boot PRO guard; its ONLY caller is the splash, so it waits for the next cold
  start, also for a user who signs in right after on that launch), `advanceProPhaseIfExpired` at boot (the same PRO
  phase is ensured post-restore by `DayRolloverObserver` -> `ensureProPhaseAfterRestore`, `day_rollover_service.dart:234`),
  `refreshFromSupabase` (also after a restore, `sync_service.dart:2269/2520`), `pushSnapshot`, `checkAndSync` (ONLY the
  splash calls it: it, with the launch sweep, `pushSnapshotNow` and health sync it carries, waits for the next COLD start),
  `evaluateAndPromote` (also at rollover and workout completion, `day_rollover_service.dart:214`,
  `workout_completion_bookkeeping.dart:294`), the migrator, `SyncQueue.drain` (registers executors that act on the user's
  queued ops, `sync_service.dart:873-885`: consistent with skipping while no owner is open), `pruneOld` (a no-op without an
  owner). The diagnose doc carries this
  table and the OI board text records that the boot entitlement guard is delayed to the next launch for this narrow case.
- **Named accepted cost of the narrowing:** an authenticated user routed to `/restoring` whose splash unmounted at 12 s
  (a slow seed/health sync after a fast start) still runs the whole tail late (OI-542 behaviour, unchanged); the
  session it opens is then opened for a user who IS on the gate path, which is not the bug.

## 4. Design (option b)
In `splash_screen.dart` (keep the `_runDeferredInit()` and `_initAndNavigate()` signature text):
1. `_navigateNext` records where it went: a private `bool? _routedToGate` = `destination.startsWith('/restoring')`
   (set from the same string it passes to `context.go`; one read of `SplashScreen.destinationFor`, not two). `/sign-in`
   and `/reset` set false. Never set when the splash unmounts without `_navigateNext` (stays null = not skipped).
2. Pure decider on `SplashScreen`: `static bool lateTailMayOpenSession({required bool enabled, required bool mounted,
   required bool? routedToGate, required bool ownerOpen})` = `!enabled || ownerOpen || routedToGate == true ||
   (routedToGate == null && mounted)`. It returns false (skip) only when the fix is enabled AND no owner is open AND
   (the splash routed away from the gate (`false`, even while `mounted` still reads true for the frame before dispose)
   OR it never routed and is gone (`null` and not mounted)). No wipe parameter (dead term). `enabled` passed in is
   `!_lateInitDisabled && guardSwitchEnabled`. Table: 2 x 2 x 3 x 2 = 24 rows.
3. In `_runDeferredInit`, after `seedIfNeeded` and the health sync (both session-free, classified below) and BEFORE
   `pushSnapshot` (`:254`), evaluate the decider ONCE into a local from `mounted`, `_routedToGate`,
   `HiveUserSession.currentOwnerFullId != null`, and the switch. The session-opening block (`pushSnapshot` through
   `pruneOld`, `:254-327`) is wrapped in `if (mayOpen) { ... }` verbatim, so `enabled == false` is byte-identical in
   behaviour. OneSignal / `NotificationInboxService.init` stay AFTER and outside the `if`. When skipped:
   `debugPrint('[Splash] late tail skipped session steps')`, no telemetry.
4. Classification (round 1, verified by reading; build re-verifies): session-opening and skipped: `pushSnapshot`,
   `ScheduledWorkoutsResyncMigrator.runIfNeeded`, `checkAndSync`, `evaluateAndPromote` (once a user exists),
   `evaluateEntitlementAtBoot`, `refreshFromSupabase`, `_autoGenerateNextPhaseForPro`. Not session-opening but skipped
   for simplicity (no-ops or unproven without an owner): `SyncQueue.drain` (shared `syncBox`; its executors may reach
   the sync layer, unread), `MessageLimitNotifier.pruneOld` (reads `userBox`, `GuardedBox.empty` with no owner).
   Kept before the decision: `warmConnection`, `seedIfNeeded` (global boxes, `seed_service.dart:262-329`), health
   `syncToHive` (mobile, `healthBox`, does not open the session). Kept after: OneSignal, inbox init.
5. Kill switch (4.6, auth): `configBox['disable_late_tail_session_guard']` via a `SplashScreen` getter copying
   `splashContainerReadsEnabled` (unreadable = enabled = fix ON; engaged = the OI-542 behaviour verbatim). Precedence:
   `disable_splash_container_reads` (old ref path) wins, because with it engaged the late tail dies anyway. Removal is
   folded into OI-561 (rename its scope to the three switches, edit its title and text in the same commit; no new OI).
   Naming row in `docs/naming_conventions.md` next to the two existing rows (`:309-310`); not in
   `docs/ship_dark_pending_review.yaml` (that file lists default-OFF flags).
6. `lib/core/services/supabase_service.dart`: one `@visibleForTesting` seam, `markInitializedForTest()` (sets
   `_initialized = true`; `resetForTest` already clears it). Production never calls it. This is the only non-splash `lib/` edit.

## 5. Cross-account / interleaving (for the diagnose `cross_account_guard` field)
Outcome to name: with the splash routed to `/sign-in` and no owner, the late tail opens NOTHING; a later sign-in as
A or B goes through the normal sign-in flow, which opens the session itself (`_ensureLocalUser`) and `/restoring`.
The OI-564 window loses its "late tail" instance (`pushSnapshot` no longer fires from a parked splash); the general
window stays OI-564. A skipped tail cannot act on a swapped account. Mirrors proven by tests: mounted splash and
splash-routed-to-gate cases are unchanged.

## 6. Tests (OI-542 harness, `test/helpers/splash_boot_harness.dart`)
Harness changes (shared; every default byte-identical for its three users `splash_late_init_container_test`,
`advance_pro_phase_in_container_behavioral_test`, `cold_start_redirect_behavioral_test`):
- `setUp({bool openSession = true})`; with false, do the `userBox.put` of the migrator flag first, then
  `HiveUserSession.closeAll()` (no change to the shared `setUpHiveForTests`).
- `FakeSeedService` gains an optional `Completer<void>? seedGate` (default null = today's immediate return) so case C can hold the SEED
  after a fast start; this is a fake change, not "fakes unchanged".
- An `/onboarding` stub route in `buildSplashTestRouter` (D redirects there; the existing stub is `/onboarding/goal` only).
- `tearDown` also sets `SupabaseService.clientOverrideForTest = null` (`resetForTest` does not clear it) and disposes a client a test built.
The REAL migrator and REAL advance are the session openers in the tail (the fakes only log); real `RankService`
(wrapped in a catch, `rank_service.dart:224-232`), `warmConnection` (wrapped) and `SyncQueue.drain` (shared `syncBox`) are inert.

Authenticated seam: `SupabaseService.instance.markInitializedForTest()` plus `clientOverrideForTest` = a signed-in client
(pattern: `clientWithSession()` in `exercise_media_client_behavioral_test.dart:322-331`: `SupabaseClient('http://127.0.0.1:1',
'stub-anon-key')` + `auth.setInitialSession(json)` with `user.id` = `kTestUserId` so client, resolver and owner agree, expiry an hour
ahead). Built inside `tester.runAsync` (GoTrue starts a timer), applied when the hold is released (marking earlier would make `initialize()`
return at once and defeat the hold). `initializerForTest` stays the hold; for C it is `async { mark + client }` (fast and authenticated).

Drain (D P1-1: file I/O of the real `openForUser` completes in the real zone but its continuation lands in the fake zone,
so waiting real time alone never progresses it): a helper `drain(tester, until, {deadline})` looping
`await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); await tester.pump();` and checking
`until()`; it THROWS at the deadline (generous, CI-safe), never gives up silently. `pump` is called outside `runAsync`.
Deterministic decision signal (D P2-1): a `debugPrint` capture (override `debugPrint` in the test, restore in tearDown)
records `[Splash] late tail skipped session steps`; A waits for THAT line, after which nothing can open the owner, then asserts
owner null (no timing-calibrated "stays null" wait). B, C, D drain on the observable (`advance:isPro` logged, owner non-null).
Teardown order (D P2-2): the final drain runs INSIDE the existing `try { body } finally { await tester.runAsync(h.tearDown) }`,
before `h.tearDown` (an `addTearDown` would run after `closeAll`).

New file `test/auth/splash_late_tail_session_guard_test.dart`:
- **A (the bug, OI done-when):** `openSession: false`, hold past 12 s (user on `/sign-in`), mark initialized with a
  saved sign-in, release; wait (drain) for the captured skip line; then owner STILL null; the log has `seedIfNeeded` and
  none of `pushSnapshot`, `checkAndSync`, `evaluateEntitlementAtBoot`, `refreshFromSupabase`; then `router.go('/home')`:
  `calls` shows the real redirect returned `/restoring`, final location `/restoring` (stub), never `/onboarding`.
- **B (mirror, mounted + null term):** start released inside 12 s with `openSession: false`: all six fake steps run in
  order and the owner becomes open (real openers; drain on `advance:isPro` and owner non-null).
- **C (mirror, routed-to-gate term):** fast authenticated start (`initializerForTest` = mark + client), SEED held through
  `seedGate` past 12 s: `_navigateNext` computes `/restoring`, the splash unmounts; release the seed: all six steps run,
  owner opens. This is the case v1 got wrong. **C-admin:** same with `/splash?next=%2Fadmin` (destination
  `/restoring?next=%2Fadmin`; kills a `== '/restoring'` mutant of the flag mapping). **C-reset:** recovery
  (`AppRouter.isPasswordRecovery`) routes to `/reset` after the hold: flag false, tail skipped, owner null (the intended improvement, test pins it).
- **C2 (mirror, owner term):** unmounted, routed to `/sign-in`, owner ALREADY open (harness default): tail runs (no I/O;
  the existing late-init case A also covers it).
- **C3 (mirror, null term):** the splash unmounted by something other than `_navigateNext` (the router is sent to `/sign-in`
  while the start is held, so `_routedToGate` stays null and `mounted` is false at release): tail skipped, owner null.
- **D (kill switch):** `disable_late_tail_session_guard` stored true: as A, but the owner becomes open and the later
  navigation ends at `/onboarding` (proves the old path, documents the bug, and proves the A drain can see an owner open
  on the unfixed tail: A is not vacuous); an unreadable `configBox` (getter try/catch) leaves the fix ON (pure getter
  test, order-dependent on the Hive-initialised flag: set it explicitly); with `disable_splash_container_reads` engaged too
  the old ref path wins (nothing runs, existing case B behaviour).
- Pure table test for `lateTailMayOpenSession`: all 24 rows (enabled x mounted x routedToGate {null,true,false} x ownerOpen),
  including (mounted true, routedToGate false) = skip and (mounted true, null) = run.
- Existing `splash_late_init_container_test.dart` case A must stay green unchanged (owner open in its harness).
- Source pins (presence only, comments stripped, `grep -c` when adding): the decider is called EXACTLY ONCE, before the
  first session step (`pushSnapshot`); the `if (mayOpen)` wraps through `pruneOld`; OneSignal sits after it; `mounted` is
  read once into a local. SoT: extend `splash_late_init_container_reads` (`docs/sot_registry.yaml:22505`) with
  `behavioral_test_path_late_tail:` (the scan regex `behavioral_test_path(?:_[a-z0-9_]+)?` accepts it; the file exists in
  the same commit), update its description and `class_constraints`; no new concept, no new gate (rule 24 n/a).
- **Mutations (rule 21), each applied (`grep -c`), the failing test name read, redden counts in the diagnose doc:**
  decider forced true (A, C3); `ownerOpen` term dropped (C2 and existing case A); `routedToGate == true` term dropped (C, C-admin);
  `(null && mounted)` term dropped (B); `routedToGate == false` skip made mounted-dependent (table row only, named honestly);
  flag recorded inverted (A, C); flag mapping `startsWith` -> `==` (C-admin); `/reset` mapped as gate (C-reset);
  decider evaluated after `evaluateEntitlementAtBoot` (A reddens because `pushSnapshot`, the migrator and `checkAndSync` then
  run unwrapped; the fake entitlement opens nothing); `if` wrapping moved so `seedIfNeeded` is skipped (A's log
  assertion); switch inverted (D); OneSignal moved inside the `if` and a second decider call (source pins). RED BEFORE
  FIX: A and C3 written and run first with the seams but without the decider: both must show a non-null owner after the drain.

## 7. Docs / process at build time
- New diagnose doc, full template, file `docs/diagnoses/<date>-splash-late-tail-opens-session-<id>.md` with a fresh 6-hex id
  named in the commit trailer `closes-diagnose: <id>`; every field `scripts/validate_diagnose_doc_lib.dart:8-17` requires,
  including `blast_radius: account`, `impact_analysis`, `regression_test_planned`, `touched_layers_checked` (tiers 1, 2, 12
  verified, 3 n/a), `cross_account_guard`, `recurrence:` and `related_bugs` e2f6b9, b8e3f1, c2e9f4, 1bfeed, a3f6d9; no
  placeholder text (`TBD`, `TODO`, `???`, `<...>`); the cost table of section 3 and the 12 s mid-tail accepted cost.
  `e2f6b9` keeps its text except its `cross_account_guard` field (names the OI-563 outcome, the OI's done-when) and its
  stale `:1062` cite (now `:1067`).
- `lib/features/auth/CLAUDE.md`: extend the splash-tail pitfall row in place. `docs/naming_conventions.md`: a row for
  `disable_late_tail_session_guard` next to `:309-310`, and `lateTailMayOpenSession`, `_routedToGate` and
  `markInitializedForTest` (extend the row at `:314` for the seam).
- OI-561 (`open_issues.md:7235`): extend title and text to the third switch; the third switch has no device check of its
  own, so its removal condition is the same OI-545/542 device checks plus the founder's phone check of a start slower than 12 s
  on an empty store; avoid the phrases on `docs/deferral_euphemisms.yaml`. Close OI-563 by moving it to `closed_issues.md`
  with the commit trailer `closes-oi: OI-563`.
- Source pins that must stay green, verified at build: `splash_no_userbox_touch_test`, `splash_post_auth_session_gate_test:105-125`,
  `sync_queue_auto_drain_test`, `pro_phase_expiry_surface_test`, `auth_invalidation_contract_test:115-160` (exactly one `Provider<`
  after comment strip: add none), `boot_onboarding_hive_first_test`, `subscription_cqrs_behavioral_test:514-522` (`indexOf` on RAW
  text: no new comment before `:297` may contain `evaluateEntitlementAtBoot()` or `refreshFromSupabase()`),
  `sync_gap_test:327-333` (the `unawaited(_read(syncServiceProvider).checkAndSync())` text), `background_restore_test:65-70`
  (`warmConnection` stays before the `if`), `splash_destination_test:98-115` (`_navigateNext` keeps `SplashScreen.destinationFor(`,
  `isRecovery: AppRouter.isPasswordRecovery`, `isAuthenticated: SupabaseService.instance.isAuthenticated`, `next: widget.next`, `context.go(`).
- Plan-review record `docs/plan-reviews/oi563-late-tail-session.md`. Gate loop before any review of the DIFF: whole-project
  `flutter analyze --no-fatal-infos`, the pre-commit gate loop, the full suite from CI via `land_pr.sh --ci-only` (the
  standing permission covers commit of this branch and its PR only). B-pass (`/code-review`) before the merge (>= account).
  No push or merge without the founder's go.

## 7.1 Round 3 folds (convergence seat: CONVERGED, 0 P0/P1, three P2 test-hygiene items, folded here)
- Real openers queue behind `_sessionLock` and the later ones take the `hive_session_reopen_noop` branch, which calls
  `ErrorTelemetry.logEvent` (`hive_user_session.dart:253`, `error_telemetry.dart:413-420`): the harness sets the existing seam
  `ErrorTelemetry.debugOnLogEventForTests` and clears it in `tearDown`; the case C client is built with a stub `httpClient` (or
  the binding's HTTP override is confirmed to fail fast) so `warmConnection` leaves no pending fake-zone timer.
- Case A's drain waits on `until: () => skipLineSeen || owner != null`, then asserts `skipLineSeen` and owner null, so the
  UNFIXED tail fails on a non-null owner (the intended red), not on a deadline.
- Every case, mounted ones (B, C2) included, pumps past the splash's 3 s minimum and 12 s timeout so no timer is pending at the end.
- Extra mutant: `routedToGate == null` runs regardless of `mounted` (the v2 formula); C3 reddens it.
- Cite fixes: `lib/features/train/services/workout_completion_bookkeeping.dart:294`; `hive_user_session.dart:630-632` is the flag raise plus the owner clear.

## 8. Points settled and still open
Settled in round 2: other openers for a parked user (none; the splash tail is the only background opener), `/reset`,
`next`, `mounted` semantics, kill-switch byte-identity and precedence, the SoT key form, blast radius (account), OI-561 consistency.
Open for round 3: does the v3 formula and test specification close every round-2 finding without a new material issue?
