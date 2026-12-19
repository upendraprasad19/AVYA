# Plan: OI-545 + OI-542, the app start (programme step 2)

Programme: `docs/plans/2026-12-01-signout-foodlog-followups.md`. Base: `main` at `9df2f1b7`.
Tier: L (auth: `app_router.dart`, `splash_screen.dart`, `supabase_service.dart`); blast radius account.
Client only: no server or database change. Execution: inline, fresh Sonnet reviewers, ×2 plan review.
Status: CONVERGED at v5 + three round-5 notes (round 1: 11 P1 + 11 P2; round 2: 5 P1 + 9 P2; round 3: 4 P1 + 10 P2; round 4: 5 P1 + 13 P2; round 5: no P0/P1, 1 P2 + 2 notes, folded in; section 7).

## 1. What is wrong, with writers and readers

### OI-545: a load on an inner address never starts Supabase
- Writer of "client started": `SupabaseService.initialize` (`supabase_service.dart:52`): `_initFuture ??=
  _doInitialize()` at `:54` (synchronous, before any await), `_initialized = true` at `:73`. Callers: the splash
  only (`splash_screen.dart` `_runDeferredInit`, its first statement) and `AuthNotifier.ensureSupabaseReady`
  (defined `auth_provider.dart:164`, the `initialize()` call at `:167`). `main.dart`, `main_dev.dart`,
  `main_prod.dart` and `app.dart` do not start it.
- Readers: `SupabaseService.isAuthenticated` (`:145`) is false until `_initialized`. `AppRouter._authRedirect`
  (`app_router.dart:665`) reads it at `:710`: false sends the user to `/sign-in`. The splash's `_navigateNext`
  reads it in `_navigateNext` (`splash_screen.dart`). No other reader runs before the splash (grep: `isAuthenticated` in
  `lib/` also appears in `splash_screen.dart` (`_runDeferredInit`), `sync_service.dart:1059`, `subscription_service.dart:1038` and
  `auth_provider.dart:797`, all after a start; `isInitialized` is `auth_provider.dart:165`).
- Mechanism: go_router takes a non-root address over `initialLocation: '/splash'` (`app_router.dart:107`). On
  web a load or refresh at `/#/home` never visits the splash, so nothing starts the client, `isAuthenticated`
  is false, and a user with a saved sign-in lands on the sign-in screen. Measured (OI-545): `/#/home` ended
  on `#/sign-in`; the same sign-in at `/` went on to `#/restoring`; a cross-tab sign-out reload did not fire on
  the `/#/home` tab. Same for a cold `/#/restoring`: `_authRedirect` returns null for it at `:698` (before the
  `isAuthenticated` read), then `RestoringScreen._kickoffRestore` (`restoring_screen.dart:107-108`) finds
  `currentUser == null` and goes to `/`, which has no route and ends on `/sign-in`.
- The friend's iOS report ("opening the app again and again goes to the sign-in page"): the founder thinks he
  opens `app.icanbefitter.com` directly in Safari, not sure. Safari restores a tab, or autocompletes the address,
  to the last hash address (`/#/home`): exactly this case. Auth log, 24 h, aggregate (queried 2026-12-02): no
  refresh-token failure, so a lost session is not the cause. **Stated as: most likely OI-545, not proven.**
  The phone check is in the final device list.

### OI-542: a splash start slower than 12 s skips the rest of init
- Writer: `_initAndNavigate` (`splash_screen.dart`) races `_runDeferredInit` against `_kInitTimeout` (12 s,
  `:96`, switch `disable_splash_init_timeout`) and calls `_navigateNext`, which moves the user off the splash, so
  the widget unmounts. `_runDeferredInit` keeps running.
- Readers (the failing reads): `ref.read` after an await at `:160` (`seedServiceProvider`), `:189` and `:203`
  (`syncServiceProvider`), `:232` and `:238` (`subscriptionServiceProvider`), and `_autoGenerateNextPhaseForPro`
  (`:281`, the call `:283`: `advanceProPhaseIfExpired(ref)`, which reads three providers at
  `pro_phase_advance.dart:172-175`, after its own `await ensureOpenedForCurrentSession()` at `:160`). Riverpod
  3.3.1 `consumer.dart:457` throws on a `ref` of an unmounted widget; `.catchError` at `:99` only prints.
  No other `ref` use after an await exists in the file (grep).
- Effect: on a slow start first-launch seeding, the snapshot push, the first sync, the boot entitlement check
  and the PRO phase advance are skipped. Measured once with every host blocked; which read threw first is not
  established, and need not be: all six are read the same way.

## 2. History
`docs/diagnoses` grep for splash, `_authRedirect`, `ref` unmounted, cold load. Prior fixes, each for ONE route
or ONE step, none for the general case: `a1f9c4` (splash 12 s ceiling), `b3f9a1` (`/admin` through `/restoring`),
`b8e3f1` (cold-boot deep link before `openForUser`: `shouldGateOnSessionOpen`), `42a98d` (`/confirm` reached
before Supabase started: `ensureSupabaseReady` in the screen), `9d5d5e` (a reload keeps the route; only the
splash and `ensureSupabaseReady` start Supabase), `7ad0c7` (splash post-auth steps), `c4b8d2` (capture the
container before the first await: the pattern for OI-542), `9f5c41` and `b7d4e2` (the recovery capture plus
`initialLocation: '/splash'`), `d5c1b8` (a redirect reading before the session opens), `dc52a4` (Hive session
init race at the splash), `b7e4c1` (the `_authRedirect` kill-switch pattern copied here, `app_router.dart:770-777`).
OI-545 is a recurrence of the "screen reached before the client starts" class
(`42a98d`) and OI-542 of the `c4b8d2` class: BOTH diagnose docs take the full template, `related_bugs:` and
`recurrence:` filled.


## 3. Design

### 3.1 OI-545
1. `SupabaseService`: `bool get initStarted => _initialized || _initFuture != null`. Sticky on purpose: a failed
   or hung start keeps it true (today a failed future is never cleared; a comment and a test pin that clearing
   it later would re-arm the redirect below). Seams, `@visibleForTesting`: `resetForTest()` (clears
   `_initialized`, `_initFuture` and the initialiser seam) and `static Future<void> Function()?
   initializerForTest`, which `initialize` uses instead of `_doInitialize` when set.
2. A pure `AppRouter.coldStartRedirectFor({required String matchedLocation, required bool hiveReady,
   required bool initStarted, required bool enabled})`. It carries NO exempt list. Returns null when `!enabled`,
   `!hiveReady` or `initStarted`; otherwise `/splash`, and `/splash?next=%2Fadmin` for `/admin`. Every location
   it sees, including `/restoring`, `/sign-in`, an unknown location (`''`, `'/'`, `'access_token=x'`) and the
   onboarding routes, goes to `/splash`: a legitimate arrival at `/restoring` or `/sign-in` always has
   `initStarted` true (the splash, or `ensureSupabaseReady`, started it), so exempting them is not needed for
   loop safety and would leave a cold `/restoring` broken.
3. Placement in `_authRedirect`: the early returns are reordered, behaviour-neutral because the conditions are
   disjoint, to: debug `/dev`, native `/admin` bounce (`:686`, `:692`, unchanged), `isOnSplash`, `isOnReset`,
   `isOnConfirm` (each still `return null`), THEN the cold-start call, THEN `isOnRestoring`'s `return null`. The
   existing exempt tests (`password_reset_redirect_flow_test.dart:209-216` greps `matchedLocation == '/reset'`)
   stay green. Native `/admin` becomes `/home` and then `/splash` (two hops, under the limit); the `next`
   branch matters on web only. `/reset` and `/confirm` stay exempt BY ORDER, not by a second list: `/confirm`
   starts the client itself (`42a98d`) and a redirect would drop its `token_hash`; `/reset` is the recovery
   screen. A review read that a cold `/#/reset` throws in `ResetPasswordScreen.initState` (`Supabase.instance`,
   `reset_password_screen.dart:50`) because nothing started the client: pre-existing, outside the OI's
   done-when ("the confirmation and password-recovery links keep working"), and the recovery link shapes
   (fragment, `?code=`) cannot be device-checked until the final device list, so this batch leaves the recovery
   screen's own start alone. At the START of the build the claim is verified by a failing probe, and one OI is
   minted for it with its terminal state written then: `Blocked on` the founder's recovery-link device check
   (`reopen_when:` that check), never a conditional.
4. The router is made testable without the static router: `@visibleForTesting static String?
   authRedirect(BuildContext, GoRouterState)` is the body; `_authRedirect` stays as the name the router
   uses and delegates (the existing greps of `_authRedirect` keep working).
5. No loop: `initialize()` assigns `_initFuture` synchronously and is the first statement of
   `_runDeferredInit`, so `initStarted` is true before the splash can navigate, whether the start succeeds,
   fails, or is still hung at the 12 s ceiling. Mutation `isInitialized` for `initStarted` strands the user on
   the splash after a hung start (T2 case 4).
6. The destination: a cold address is not kept except `/admin`. A cold `/restoring?next=%2Fadmin` reload becomes
   `/splash` and drops `next` (the redirect sees the matched path only): stated, accepted. `SplashScreen` takes
   `String? next`; the `/splash` pageBuilder passes `state.uri.queryParameters['next']` (go_router decodes it
   once; the allowlist is the exact string `/admin`, as in `restoring_screen.dart:57-59` and the route at
   `app_router.dart:188`). A pure `SplashScreen.destinationFor({required bool isRecovery, required bool
   isAuthenticated, String? next})` returns `/reset` (recovery first, `next` never overrides it), `/sign-in`, or
   `AppRouter.restoringRedirectFor(next ?? '')`. Because that call crosses libraries, the
   `@visibleForTesting` annotation on `restoringRedirectFor` (`app_router.dart:657`) is REMOVED in the same
   commit (its callers only call it; an annotated cross-library call is an analyzer warning that aborts the
   push). The annotation comes off in commit 1, with `destinationFor`, so no intermediate state analyzes red. `_navigateNext` reads `widget.next` live.
7. `/sign-in` is NOT exempt: a signed-out user who cold-loads `/#/sign-in` now sees the 3 s splash first (cost
   stated), a signed-in one reaches `/restoring` (the gap closes).
8. Kill switch (CLAUDE.md 4.6, auth): `configBox['disable_cold_start_via_splash']`, default not set (fix enabled).
   Read through a PUBLIC `@visibleForTesting` static on `AppRouter` (same library as its only production caller), named positively, `coldStartViaSplashEnabled`, that mirrors
   `_signOutGuardEnabled` (`app_router.dart:777`): TRUE on any throw or missing box, false only on a stored
   `true`. A synchronous Hive `get` per navigation, as that guard. With the switch engaged the new block returns
   null and the original early returns decide, unchanged. The switch is device-local with no field lever
   (OI-95): a field rollback is a revert; the removal OI says so.
   Web-only branch seam: `@visibleForTesting static bool? debugIsWebForTests`; the `/admin` bounce at `:692`
   reads `!(debugIsWebForTests ?? kIsWeb)`, so a VM test can reach the web branch.
9. Not changed: `main.dart`, the password-recovery capture, the 12 s ceiling, a failed start never being
   retried (a sign-in tap after a failed first start rethrows the same failed future until a reload: unchanged;
   clearing `_initFuture` is NOT the fix, see 1). `reload_url.dart`'s bare-pathname workaround and the OI-526
   sentence about it stay true but become belt and braces: said so in the doc update.

### 3.2 OI-542
1. `splash_screen.dart` keeps `_runDeferredInit()` and `_initAndNavigate()` as they are (`splash_no_userbox_touch_test.dart:48-51` locates `Future<void> _runDeferredInit() async {` in a 4000-character window and
   `void initState() {` in a 3000-character one, and its helper returns `''` and passes vacuously when a signature changes; the new
   `initState` lines stay inside that window and add no `userBox` text; the plan adds lines at the top of `_initAndNavigate` only). New: `late final ProviderContainer
   _container`, assigned in `initState` from `ProviderScope.containerOf(context, listen: false)` before
   `_initAndNavigate()` (legal in `initState`: it uses `getElementForInheritedWidgetOfExactType`; the root
   container outlives the widget; same pattern as `food_logger_section.dart:220`, `edit_profile_screen.dart:1907`).
   The switch (3) is read at the top of `_initAndNavigate`, BEFORE `_runDeferredInit()` is invoked (that call runs
   synchronously through `initialize()` and then suspends; the existing `timeoutDisabled` read is after it, so its
   placement is not copied). `_lateInitDisabled` is a plain `bool` field set in `initState` (default false), then
   re-read at the top of `_initAndNavigate`, so a test that drives `_autoGenerateNextPhaseForPro` alone never hits
   a `LateInitializationError`. Each of the five reads (`:160`, `:189`, `:203`, `:232`, `:238`) becomes
   `_read(provider)`: `T _read<T>(Provider<T> p) => _lateInitDisabled ? ref.read(p) : _container.read(p)`
   (typed on `Provider<T>`: `ProviderListenable` is not exported by `flutter_riverpod.dart` 3.3.1; all five are
   `Provider<X>`, `service_providers.dart:80`, `:91`, `:179`). Same
   statements, same order, no provider built earlier than today.
2. `lib/shared/services/pro_phase_advance.dart`: ONE private body `_advanceBootstrapped(Future<bool> Function()
   run)` holding `withPhaseAdvanceLock<bool>(..., ifBusy: false)` and the `ensureOpenedForCurrentSession()`
   bootstrap, placed after `advanceProPhaseIfExpired(WidgetRef)` and before `runProPhaseAdvance` (the slice pinned
   at `pro_phase_advance_behavioral_test.dart:997-1010` runs between those two and requires the bootstrap text; it
   still finds it). `advanceProPhaseIfExpired(WidgetRef)` becomes `_advanceBootstrapped(() => runProPhaseAdvance
   (ref))`; the new public `advanceProPhaseIfExpiredIn(ProviderContainer c)` is `_advanceBootstrapped(() async
   => (await _runAdvanceWith(subscription: c.read(...), schedule: c.read(...), sync: c.read(...))).generated)`.
   One lock and bootstrap body, two entries, no copy. `runProPhaseAdvance` and the card's call are untouched. New `@visibleForTesting void debugResetAdvanceLockForTests()` clears
   `_advanceInFlight` and `_advanceDone` (`debugResetProPhaseEnsureState` only clears `_ensureEventKeys`; nothing else can
   undo a held lock, and a T4 unmount can land mid-advance). The
   splash call is `_lateInitDisabled ? advanceProPhaseIfExpired(ref) : advanceProPhaseIfExpiredIn(_container)`.
3. Kill switch (CLAUDE.md 4.6, sync/entitlement boot): `configBox['disable_splash_container_reads']`, default
   not set (fix enabled), public `@visibleForTesting` static `SplashScreen.splashContainerReadsEnabled` (declared in `splash_screen.dart`, the library that uses it: a cross-library call to a `@visibleForTesting` member is an analyzer warning that aborts the push): TRUE on any throw or
   missing box, false only on a stored `true`; engaged, the splash runs the old `ref.read` bytes (the container is
   still assigned, harmless). Device-local, no field lever (OI-95), stated in the removal OI. Both switches have ONE removal OI, minted at the START of the
   build (`mint_oi.sh`), which is what CLAUDE.md 4.6 step 4 asks.
4. Interleaving, now stated: after the fix the late tail (seed, snapshot push, `checkAndSync`, boot entitlement,
   refresh, phase advance, `SyncQueue.drain`) runs while `/restoring`, `/sign-in` or Home is on screen, and
   possibly across a sign-out or account switch; a hung start can land the tail on `/sign-in` with a valid session
   (before the fix it threw at the unmounted ref). Checked, to be cited in the diagnose doc: on the fast path
   the same steps already overlap the restore (`checkAndSync` says so, `sync_service.dart:1062-1066`, and runs its
   own `_ensureSessionOpen`); `evaluateEntitlementAtBoot` and the advance open the session for the CURRENT account
   (`ensureOpenedForCurrentSession`; the advance returns false on a null uid); `planWindowPinnedByAdvance` pins a
   restore against the advance; `checkAndSync`'s restore and sync legs carry `ownerChangedSince` guards (`pushSnapshotNow` does not: OI-564, a window every caller has). The splash advance has no
   `expectedUid` (only the ensure path passes one): a late run under a swapped account acts on the account that
   is open NOW, the same one the fast path acts on. `seedIfNeeded`: it seeds on first launch AND on a library version upgrade
   (`seed_service.dart:262-300`; the retired-id prune is in `_seedExercises`, `:350-367`), and five other callers seed for themselves
   (`onboarding_provider.dart:635`, `regenerate_plan_planner.dart:212`, `train_provider.dart:906`,
   `workout_schedule_read_service.dart:220` and `:399`); the flags are set only after the writes finish, so a late
   splash seed can overlap another caller's seed. Read in review: `putAll` is keyed and idempotent, and the prune deletes only
   `retiredLibraryIds(entries)` minus the shipped ids, so no interleaving deletes a row a `putAll` writes or revives a
   retired id; two overlapping seeds duplicate work and lose nothing. So NO guard is added to a path five other callers
   use; the claim is pinned by T6 instead.


## 4. Tests (failing first, then mutated)

Order of work. Commit 1 is SEAMS ONLY with no behaviour change, not a `fix(` commit, never pushed on its own:
`initStarted`, `resetForTest`, `initializerForTest` (an `async` closure, or wrapped `Future<void>.sync`, so a
throwing seam still assigns `_initFuture`), `debugIsWebForTests`, `authRedirect` delegating, the pure
`coldStartRedirectFor`, `SplashScreen.next` / `destinationFor` unused, `_container` / `_read` still reading `ref`,
`advanceProPhaseIfExpiredIn` + `_advanceBootstrapped` + `debugResetAdvanceLockForTests`, `skipPluginBootForTest`, the
two getters. Tests are written and RUN against it and each failing test name is recorded. Honest accounting of what is
red there: RED on today's behaviour are T2 cases 1, 2, 3, 4, 6, 7 and T4 case A (first failing assertions: T2-1/2/7
`find.byType(SplashScreen)` because today the splash is never mounted; T2-3/4 seam call count 0 instead of 1; T2-6 first
location `/sign-in` instead of `/splash?next=%2Fadmin` (web) or `/splash` (native); T4 case A the log is `[]` because
`ref.read` at `:160` throws on the unmounted widget). GREEN there by construction, proven only by their mutants: T1
(new function; compile-red until commit 1 has it), T5 (the new entry exists in full), the T3 `destinationFor` table, T2-5
and T4 case B. Commit 2 is the behaviour change that turns the red ones green. No push between the two.

Shared harness `test/helpers/splash_boot_harness.dart` (T2, T4, T5): `setUpHiveForTests` inside `runAsync`
(`test/helpers/hive_test_setup.dart:29`, user session opened ONCE in setUp, `kTestUserId`); in the same `runAsync` the
migrator's done-flag `userBox['apk_test_14_completion_resync_done'] = true` (otherwise
`ScheduledWorkoutsResyncMigrator.runIfNeeded` ends with an awaited real Hive `put`, `scheduled_workouts_resync_migrator.dart:98`,
whose continuation lands in the fake zone and can hang the next close); `HiveUserSession.debugCurrentUidResolverForTests =
() => kTestUserId` (the real session seam, as `pro_phase_ensure_current_behavioral_test.dart:133`; the cited
`pro_phase_advance_behavioral_test.dart:350` uses no seam); a `ProviderScope` with fake seed / sync / subscription /
schedule services that append one line per CALL to ONE shared log (`seedIfNeeded`, `pushSnapshot`, `checkAndSync`,
`evaluateEntitlementAtBoot`, `refreshFromSupabase`, `advance:isPro`); the subscription fake's `isPro()` returns false, so
the advance body ends at its first line (`_runAdvanceWith` returns before `isPhaseExpired` and `pushSnapshot`); a single
`advance:isPro` line is the witness that the container arm reached the advance (the sync read is not a call, and a
provider build log cannot tell `:189` from `:203`); `SplashScreen.skipPluginBootForTest = true`; kill-switch cases write
`configBox` inside `runAsync`. tearDown: `SupabaseService.resetForTest()`, `AppRouter.isPasswordRecovery`,
`recoveryRefreshToken`, `recoveryAccessToken` back to defaults, `debugIsWebForTests = null`, the uid resolver null,
`debugResetAdvanceLockForTests()`, Hive closed after the session per the "testWidgets + Hive close hang" memory.
Nothing in the repo has mounted the real `SplashScreen` in a VM before: the first mount is a spike, its findings go in
the diagnose doc.

- T1 `test/router/cold_start_redirect_test.dart`, the pure function: `/home`, `/train`, `/restoring`, `/sign-in`,
  `/admin` (expects `/splash?next=%2Fadmin`), `/onboarding/goal`, `''`, `'/'`, `'/access_token=x&type=recovery'`
  with `initStarted: false` expect `/splash`; every row with `initStarted: true`, `enabled: false` or `hiveReady:
  false` expects null. The two getter cases ("TRUE when the box throws, false only on a stored `true`") run FIRST in
  their group, before any Hive set-up (the Hive `_initialized` flag is never un-marked in the isolate).
- T2 `test/router/cold_start_redirect_behavioral_test.dart`: a PRIVATE `GoRouter` per test (never the static
  `AppRouter.router`) whose `redirect` is `(c, s) { calls.add(s.uri.toString()); return AppRouter.authRedirect(c, s); }`
  (so the hop chain, e.g. native `/admin` -> `/home` -> `/splash`, is asserted from `calls`), stub pages for `/sign-in`,
  `/restoring`, `/home`, `/admin`, `/reset`, `/confirm`, the REAL `SplashScreen` at `/splash`, the shared harness.
  TABLE-DRIVEN over the T1 rows through the real `authRedirect`, each asserting the first-pump location, the seam call
  count, and the drained location (so a cold `/sign-in`, `/onboarding/goal` and `/restoring` are covered at the call
  site: an early `return null` for an auth or onboarding route placed before the call reddens it). Locations are read from
  `router.routerDelegate.currentConfiguration.uri` after the frame settles (not `routeInformationProvider.value`).
  Pump by duration past the 3 s minimum, the 12 s ceiling and the 300 ms transition (the dot animation never settles).
  Cases 1-2, 5, 6 use a THROWING initialiser so the tail never runs (the tail belongs to T4). (1) cold `/home`
  unauthenticated: first `/splash`, drained `/sign-in`. (2) cold `/restoring`: first `/splash`, drained `/sign-in`.
  (3) failed start: same shape, no loop. (4) HUNG start (seam never completes): drained `/sign-in`. (5) guards, GREEN
  before the fix: cold `/reset` and `/confirm?token_hash=x` stay on their stubs with the seam never called; kill switch
  engaged, `/home` gives today's `/sign-in` with no splash. (6) `/admin`: `debugIsWebForTests = true`, hung seam, first
  `calls` entry then `/splash?next=%2Fadmin`; `false`: `calls` = `/admin`, `/home`, `/splash`. (7) recovery chain, owns
  its tail (completing seam, the harness's fakes and the migrator flag in place): location
  `/access_token=x&type=recovery`, `AppRouter.isPasswordRecovery = true`, `recoveryRefreshToken` set, drained location is the
  `/reset` stub, no throw (the splash's `setSession` is inside its try). The `hiveReady:` argument at the call site is
  pinned by a source pin on `hiveReady: HiveService.instance.isInitialized` (T2 cannot un-mark Hive).
- T3 `test/auth/splash_destination_test.dart`: `SplashScreen.destinationFor` table (recovery beats `next`; unauthenticated;
  authenticated with `/admin`, `/home`, a foreign address, `null`); the route hop: the match list is obtained as
  `photos_hub_route_resolution_test.dart:51` does (`AppRouter.router.configuration.findMatch(Uri.parse('/splash?next=%2Fadmin'))`,
  no mount), `configuration.buildTopLevelGoRouterState(matchList)`, the `/splash` pageBuilder called under a `Builder`
  context, the child is a `SplashScreen` with `next == '/admin'`; the `destinationFor(... next: widget.next)` call in
  `_navigateNext` is a PRESENCE pin (a VM cannot make `isAuthenticated` true), `presence_only` with that reason.
- T4 `test/auth/splash_late_init_container_test.dart`: the splash in a private GoRouter with a `/sign-in` stub, the harness,
  the initialiser seam HELD past 12 s; pump 13 s plus the transition (the splash unmounts, the stub shows), release the
  hold BEFORE the scope is disposed, then the shared log is exactly `seedIfNeeded`, `pushSnapshot`, `checkAndSync`,
  `evaluateEntitlementAtBoot`, `refreshFromSupabase`, `advance:isPro`, each once, and the user is on `/sign-in`. The Hive
  session is opened in setUp, so the advance's `ensureOpenedForCurrentSession` does no file I/O. Case B, kill switch
  engaged: the log is empty (the seed read at `:160` is first and throws). `skipPluginBootForTest` guards the native-only
  block (HealthSync, OneSignal, `NotificationInboxService.init`) and `MessageLimitNotifier.pruneOld` (reads `userBox`);
  checked safe without a seam: `RankService.evaluateAndPromote` (null user), `warmConnection` (null uid),
  `HealthSyncService.isEnabled` (configBox default), `SyncQueue.drain` (reads `syncBox` only), re-checked when the spike runs.
- T5 `test/contracts/advance_pro_phase_in_container_behavioral_test.dart`: `advanceProPhaseIfExpiredIn` driven with a plain
  `ProviderContainer` and the uid resolver: with a uid, `isPro` is called with NO `WidgetRef` and `phaseAdvanceInFlight` is
  null afterwards (the lock is released); with the resolver returning null it returns false and `isPro` is never called.
- T6 `test/contracts/seed_overlap_behavioral_test.dart`: a plain `test()` (not `testWidgets`, so no `runAsync`), the
  `test/contracts/library_seed_v21_upgrade_behavioral_test.dart` pattern (`setUpHiveForTests`, real `rootBundle` and `compute`):
  pre-seed a retired id (for example `E241`) and a community UUID row, run two `seedIfNeeded()` via `Future.wait` on an
  upgrade-needed box: one end state, retired id absent, shipped ids present, the community row present, version keys set.
  Mutants (each confirmed applied with `grep -c`): delete the `pruneRetired(... retiredLibraryIds(...))` line (retired id
  survives, red); delete the `putAll` (shipped ids missing, red). The `.difference(shipped)` mutant is NOT used: it is covered
  by `library_seed_prune_behavioral_test.dart:35-38` and changes nothing with the real bundle.
- Source pins REPOINTED, never loosened (grep `ref.read(` over `test/` first): `sync_gap_test.dart:326-337` (the
  `checkAndSync` regex accepts `_read(syncServiceProvider)`), `pro_phase_expiry_surface_test.dart:75` (requires
  `advanceProPhaseIfExpiredIn(_container)` in the `_autoGenerateNextPhaseForPro` body AND keeps the old-arm text scoped to
  the switch), `splash_post_auth_session_gate_test.dart:117` (same two-arm requirement), `subscription_cqrs_behavioral_test`
  (`await` within 60 chars before `evaluateEntitlementAtBoot()`), `background_restore_test`, `boot_onboarding_hive_first_test`,
  `splash_no_userbox_touch_test` (add: body found and non-empty), `sync_queue_auto_drain_test`,
  `password_reset_redirect_flow_test`, and the `:997-1010` slice (extended: the helper holds the bootstrap and both entries
  call it; `indexOf('Future<bool> advanceProPhaseIfExpired')` must keep hitting the WidgetRef entry, so the helper and
  `...In` sit AFTER it).
- Mutations (read the failing test name; a compile error is not red; confirm each applied with `grep -c`): remove the redirect
  call (T2-1, T2-2); `isInitialized` for `initStarted` (T2-4 strands, T2-3); move the call below `isOnRestoring` (T2-2); move
  the call ABOVE `isOnSplash` (T2-6 web only: `/splash?next=%2Fadmin` is redirected to `/splash` and `next` is dropped; there
  is no loop, a redirect to the same location stops) and above `isOnReset` / `isOnConfirm` (T2-5); make `initStarted`
  non-sticky (T2-3); engage each switch's default the wrong way (T2-5, T4 case B); drop the switch try/catch (T1); drop
  `enabled` (T2-5); `matchedLocation: ''` passed to `coldStartRedirectFor` (T2-6 web); `hiveReady: true` constant (the source
  pin); an early `return null` for `isOnAuthRoute` / `isOnOnboarding` before the call (T2 table); drop the `next` thread in the
  pageBuilder (T3 route hop) or in `destinationFor` (T3 table); drop the recovery-first order in `destinationFor` (T2-7, T3);
  each of the five `_read` back to `ref.read` separately (T4); the advance arm back to `advanceProPhaseIfExpired(ref)` (T4
  `advance:isPro` line, the repointed pin); `_advanceBootstrapped` dropping the bootstrap (T5, the slice pin). There is no
  exempt list to drop. Existing suites run targeted: `auth_redirect_session_open_guard_test`,
  `signout_router_guard_behavioral_test`, `restoring_next_destination_test`, `password_reset_redirect_flow_test`,
  `test/router/plan_generation_redirect_test.dart`.

## 5. Paperwork
Two full diagnose docs; each `fix(...)` commit carries `closes-diagnose: <id>` for both and `closes-oi:` for both;
each doc's `sot_registry_entry:` names its NEW concept (the citations gate resolves it, so the registry entries land in the SAME commit as the docs and every cited test path exists in it). Each diagnose doc carries `impact_analysis`, `blast_radius: account`, a `touched_layers_checked` block with at least one `verified` or `fixed_in_this_batch` entry, and no `TBD`/`TODO`/`<...>` text in its front matter; each registry entry also carries `description`, `hive`, `cloud` by the existing shape (`password_recovery_session`, `sot_registry.yaml:15647`).
SoT registry (the concept `splash_post_auth_session_gate` is NOT in the registry, it is only a diagnose field), two
NEW concepts, each with `domain: auth_profile`: `web_cold_start_via_splash` (writer `initialize` in
`supabase_service.dart`; readers `_authRedirect`, `_navigateNext`, `_kickoffRestore`; `behavioral_test_path:` T2) and
`splash_late_init_container_reads` (writer `_initAndNavigate`; readers the six services; `behavioral_test_path:` T4, a
sibling key `behavioral_test_path_advance:` T5 and `behavioral_test_path_seed:` T6, one scalar per key, as Gate 42 reads them; the call-site text pins
`presence_only` with a reason). `method:` is a BARE name (the parity gate takes the first identifier of a dotted
`method:` and requires it inside the `line_range` slice). Four files change, so recompute by hand, in the LAST edit, every
registry `line_range` into `app_router.dart`, `splash_screen.dart`, `supabase_service.dart` and `pro_phase_advance.dart`:
the gated `line_range:` lines `:15299` (`postSessionRedirect` 797-808, 1 line of slack), `:15304` (`_authRedirect` 616-708),
`:1313` (`_autoGenerateNextPhaseForPro`, `splash_screen.dart` 231-291, certain to shift), `:6470` (`_runAdvanceWith` 188-313); and the
ungated ones that will go stale, recomputed too: `supabase_service.dart` single-number cites at file lines 15504, 15508, 15512,
15516, 15521 (239, 278, 359, 387, 283) and 19665 (150-215), `splash_screen.dart` 128-135 (file line 2364), `app_router.dart`
138-158 (`:15803`, already stale) and 557-566 (`:4669`, `:7315`, already stale); the stale prose cites at `sot_registry.yaml:1187` and
`pro_phase_advance.dart:351` are repointed.
`docs/naming_conventions.md`, in the section-8 table (`| **term** |` rows; both switches and getters, `initStarted`, the seams); `lib/features/auth/CLAUDE.md` pitfall
row; `lib/core/services/CLAUDE.md`: the OI-526 row's sentence gets "since OI-545 the router sends a cold load to the
splash first", and the `pro_phase_ensure_current` row's "splash_screen (unchanged advanceProPhaseIfExpired)" is
amended; `dart run scripts/check_context_artifact_budget.dart` (then `--record` if intended). The new
`c.read(workoutScheduleServiceProvider)` carries the same `// ignore: deprecated_member_use` as
`pro_phase_advance.dart:173`. CLAUDE.md rule 24: no new `check_*.dart` gate, so no ledger entry. Board: OI-545 and
OI-542 closed with the batch; OI-559's closed entry line "Device check (founder): see OI-560" and OI-560's "Blocked on"
drop the device check (founder skipped it, 2026-12-02); at the START of the build, via `mint_oi.sh`: ONE OI for both
switches' removal, and ONE OI for the cold `/reset` start (3.1.3). Then: plan-review record
`docs/plan-reviews/oi545-web-start.md`, B-pass (2 seats + delta), `land_pr`, retire worktree.

## 6. Device checks (bunched into the programme's final list, not run now)
iPhone Safari: open `app.icanbefitter.com/#/home` with a saved sign-in, it must reach Home (after a short
splash), not the sign-in screen; close Safari and reopen it several times (the friend's flow); the same on
Android Chrome and desktop with a refresh on an inner screen and on `/#/restoring`; and (for the cold `/reset` OI) a
password-recovery link, both link shapes.

## 7. Review findings folded in
Round 1: history/recurrence; source pins; advance slice; switch and interleaving; reset seam; `next` plumbing;
`/sign-in` cost; mint at start; cold `/restoring`; `destinationFor`; singleton leak, hung-start case, sticky
`initStarted`; T4 seams; vacuous grep; native `/admin` chain; pump past the transition.
Round 2: `restoringRedirectFor` annotation; the registry concept does not exist, range repoint; the old-arm pin going
vacuous; more history; `seedIfNeeded`; trailers, budget, rule 24, record; private GoRouter per test and `authRedirect`;
the advance call site pinned; `next` route hop; the exempt list removed by reordering; `pruneOld` seam and
switch-engaged case; one shared lock body; public getters, switch read before the `_runDeferredInit()` call; the late
tail on `/sign-in`; nits.
Round 3 (production design unchanged; test specification and mechanics): T2 cases that could not fail on today's code
(the splash-visited assertion, seams-first commit, guards labelled); the harness (`setUpHiveForTests`, `ProviderScope`,
throwing seam for the tail-free cases); the real session seam `debugCurrentUidResolverForTests` (the cited line 350 was
wrong); per-call counters in one log; ON/OFF naming made positive; the web `/admin` branch seam; the recovery chain case;
bare `method:`, sibling behavioural keys, `domain:`, concept names in the diagnose docs; the full range list and the
fourth file; the mutations of the exemption-by-order; the corrected `seedIfNeeded` claim; `SyncQueue.drain`;
`_lateInitDisabled` as a plain field; the cold `/reset` OI minted at build start with a terminal state; citations.
Round 4 (production design unchanged; test/harness/registry specification): `_read` typed on `Provider<T>` (`ProviderListenable`
is not exported); T4's advance witness is the single `advance:isPro` line (the sync read is not a call, `_runAdvanceWith`
returns early); `debugResetAdvanceLockForTests` (the lock had no reset seam); the migrator's awaited Hive write neutralised in
the harness; honest red/green accounting for commit 1 and a non-`fix(` seams commit; the `/splash?next=` mutation attributed to
T2-6; table-driven T2 (cold `/sign-in`, `/onboarding/goal`), the `hiveReady` pin; the two getters declared in the library that
uses them; `calls` log, `currentConfiguration.uri`, `runAsync` config writes, recovery statics reset; case 7 owns its tail;
T6 pins the seed-overlap claim (no guard added); the `async` seam; the registry `line_range:` lines and the ungated cites;
diagnose-doc fields; naming-table section.
Round 5 (convergence seat, no P0/P1): T6 named as a plain `test()` with two mutants that redden (the `.difference` mutant dropped);
the annotation removal moved to commit 1; the `splash_no_userbox_touch_test` rationale reworded.
