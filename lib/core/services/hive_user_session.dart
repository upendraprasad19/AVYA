import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:synchronized/synchronized.dart';

import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'singleton_lifecycle_registry.dart';
import 'supabase_service.dart';

/// Owns the per-user Hive box lifecycle. Opens namespaced boxes
/// (`<box>_<8hex>`) when the user signs in; closes them on sign-out.
///
/// User-scoped boxes — userBox / workoutBox / nutritionBox / healthBox /
/// coachBox / customBox / notificationsBox — are physically separate
/// Hive box files per user. Cross-account leaks become impossible at
/// the storage layer: Avyaansh's sign-in opens `coachBox_94368fd4`,
/// which has no relationship to Upendra's `coachBox_5f0a13b2`.
///
/// Shared boxes — exerciseBox / foodBox / configBox / syncBox — are
/// owned by `HiveService` directly and stay open across the app
/// lifetime; they are NOT touched by this class.
///
/// Bootstrap order (cold start):
///   1. main.dart runs `HiveService.instance.init()` — opens shared
///      boxes only.
///   2. Auth resolves → `_ensureLocalUser` → on success
///      `HiveUserSession.openForUser(user.id)` opens the 7
///      user-scoped boxes.
///   3. UI mounts. Reads through `HiveService.instance.userBox` etc.
///      transparently route to the namespaced box via
///      `currentOwnerHash`.
class HiveUserSession {
  HiveUserSession._();

  /// Test-only seam for [ensureOpenedForCurrentSession]'s uid lookup. See
  /// that method's doc comment. Mirrors `debugAuthUidResolverForTests`
  /// (guarded_box.dart) — production leaves this null.
  @visibleForTesting
  static String? Function()? debugCurrentUidResolverForTests;

  /// Test-only: pretend to run on web (or not). Production leaves this null.
  @visibleForTesting
  static bool? debugIsWebForTests;

  /// Test-only: runs inside each web wipe attempt, before the box is
  /// cleared, so a test can make an attempt fail. Production leaves it null.
  @visibleForTesting
  static Future<void> Function(String root)? debugBeforeWebWipeClear;

  /// Test-only (OI-526 gap 1): awaited at the TOP of each box iteration of
  /// [_closeAllLocked] and [_deleteAllFilesForCurrentUserLocked] (web and
  /// native), OUTSIDE every per-box try/catch, so a test can pause the loop
  /// between boxes inside the held [_sessionLock] or throw out of the method
  /// to prove its `finally`. Production leaves it null.
  @visibleForTesting
  static Future<void> Function(String root)? debugTeardownStepHookForTests;

  /// Test-only: awaited INSIDE the per-box try of [_closeAllLocked] and of the
  /// native [deleteAllFilesForCurrentUser], before the close, so a test can make one close throw (a VM cannot make a real
  /// `Box.close()` throw: closing a closed Hive box is a no-op).
  @visibleForTesting
  static Future<void> Function(String boxName)? debugCloseBoxForTests;

  /// Test-only: awaited inside [_openRoot] before `Hive.openBox`, so a test
  /// can make an open throw (a VM cannot otherwise force a Hive open error).
  @visibleForTesting
  static Future<void> Function(String boxName)? debugOpenBoxForTests;

  /// OI-526 §4.6 kill switch, stored in `migrationBox` (never cleared by
  /// `clearAllData`; a `configBox` flag would be wiped mid-sign-out).
  /// `true` restores the old teardown order and no box repair.
  static const String hardeningSwitchKey = 'disable_signout_teardown_hardening';

  static bool _sessionWipeRunning = false;

  /// The box roots of [uid] that their last [deleteAllFilesForCurrentUser]
  /// could not wipe. Kept by user: a wipe of somebody else changes nothing here.
  static Set<String> wipeFailuresOf(String uid) =>
      Set.unmodifiable(_wipeFailures[uid] ?? const {});
  static final Map<String, Set<String>> _wipeFailures = {};

  /// True while [deleteAllFilesForCurrentUser] is wiping the session (owner
  /// already cleared, boxes closing). NOT `@visibleForTesting`: production
  /// readers (`wrapUserScopedBox`, `MigratedKey`, the router) consult it.
  /// Distinct from the tab mixin's `isSessionTearingDown`, which means "the
  /// auth token is `<anon>`".
  static bool get isSessionWipeRunning => _sessionWipeRunning;

  /// Cached value of the kill switch ([hardeningSwitchKey]), refreshed under
  /// [_sessionLock] at the start of [_openForUserLocked] and
  /// [_deleteAllFilesForCurrentUserLocked] by [_refreshHardeningSwitch], so the
  /// ~120 `ensureOpenedForCurrentSession` call sites never read a box.
  static bool _hardeningOff = false;

  /// The cached kill switch ([hardeningSwitchKey]): true = the teardown runs
  /// every step as before, with no supersession gate (OI-526 gap 2). Refreshed
  /// only inside the open and wipe locks, so a flip takes effect from the next
  /// sign-in or wipe.
  static bool get isSignOutHardeningOff => _hardeningOff;

  static int _sessionOpenGeneration = 0;

  /// Counts the NEW sessions this process opened: bumped only where
  /// [_openForUserLocked] assigns a new owner, never on the same-owner early
  /// return (routine `openForUser(A)` calls would otherwise make a legitimate
  /// wipe look superseded). Read by `TeardownGate`.
  static int get sessionOpenGeneration => _sessionOpenGeneration;

  /// root -> when its last repair open failed. A box in here is left alone for
  /// [_repairCooldown] so a box that cannot open does not make every
  /// `ensureOpenedForCurrentSession` call take the lock, retry and report.
  static final Map<String, DateTime> _repairFailedAt = <String, DateTime>{};
  static const Duration _repairCooldown = Duration(seconds: 60);

  /// Reads the kill switch SILENTLY: unreadable (box closed, `HiveService` not
  /// initialised) means the fix stays ON. Silent on purpose: piece 1's
  /// `hive_web_signout_wipe_behavioral_test.dart` T9' asserts the wipe path
  /// reports nothing when `migrationBox` is closed.
  static void _refreshHardeningSwitch() {
    try {
      _hardeningOff =
          HiveService.instance.migrationBox.get(hardeningSwitchKey) == true;
    } catch (_) {
      _hardeningOff = false;
    }
  }

  @visibleForTesting
  static void debugResetHardeningCacheForTests() {
    _hardeningOff = false;
    _repairFailedAt.clear();
  }

  static bool get _isWeb => debugIsWebForTests ?? kIsWeb;

  /// APK Test #15.4 / B1 Layer B — observable mirror of
  /// [_currentOwnerFullId]. Flutter `ValueNotifier` so Riverpod's
  /// `hiveSessionOwnerProvider` can watch it without polling.
  ///
  /// Mutated under [_sessionLock] from [_openForUserLocked],
  /// [_closeAllLocked], and [_deleteAllFilesForCurrentUserLocked].
  /// Always reflects the latest value of [_currentOwnerFullId].
  ///
  /// Test code may NOT mutate this directly — go through the three
  /// locked methods so the lock invariant is preserved.
  static final ValueNotifier<String?> currentOwnerListenable =
      ValueNotifier<String?>(null);

  /// 8-hex prefix of the currently signed-in user.id. Null when no
  /// user-scoped boxes are open (cold start before sign-in,
  /// post-sign-out before the next sign-in).
  static String? _currentOwnerHash;

  /// Full user.id of the current owner. Stored alongside the hash so
  /// guards can compare full ids without depending on prefix collisions.
  static String? _currentOwnerFullId;

  /// APK Test #15.1 / Bug C — serialization lock around the three
  /// methods that mutate `_currentOwnerHash` / `_currentOwnerFullId`:
  /// `openForUser`, `closeAll`, `deleteAllFilesForCurrentUser`.
  ///
  /// Pre-fix the three methods could interleave on the Dart event loop
  /// during signOut → signUp transitions. Founder's sumit1 leak
  /// (2026-05-11): signOut started `clearAllData` (slow), signUp's
  /// `openForUser` yielded into the middle of it, both paths mutated
  /// the static state before either finished. Telemetry captured
  /// `hive_session_opened userId=428cd70c` BEFORE
  /// `hive_session_closed userId=d7a67a37` plus a follow-on
  /// `hive_session_reopen_noop` — a clear race signature.
  ///
  /// With the lock, the second caller blocks until the first finishes,
  /// so static-state observers always see a consistent view.
  ///
  /// closes-diagnose: 2026-05-12-cross-account-mutex-c7d4f6
  static final Lock _sessionLock = Lock();

  static String? get currentOwnerHash => _currentOwnerHash;
  static String? get currentOwnerFullId => _currentOwnerFullId;

  /// The 7 user-scoped box roots. Each gets `_<hash>` appended at open.
  static const List<String> userScopedBoxRoots = <String>[
    HiveService.userBoxName,
    HiveService.workoutBoxName,
    HiveService.nutritionBoxName,
    HiveService.healthBoxName,
    HiveService.coachBoxName,
    HiveService.customBoxName,
    HiveService.notificationsBoxName,
  ];

  /// Compute the namespaced box name for a given root + user.id.
  /// `userBox` + `5f0a13b2-...` → `userBox_5f0a13b2`.
  static String namespacedBoxName(String root, String userId) {
    final hash = userId.replaceAll('-', '').substring(0, 8);
    return '${root}_$hash';
  }

  /// C-7 (audit-2026-05-11) — shared helper any startup/background
  /// service can call to ensure the user-scoped Hive boxes are open
  /// for the *current* Supabase session before reading them.
  ///
  /// Returns the auth uid on success, or `null` if there's no live
  /// session (caller should short-circuit). Idempotent — when the
  /// session is already open for the same uid this is a fast no-op.
  ///
  /// Lifted from the pre-existing `SyncService._ensureSessionOpen` so
  /// `RankService`, `SubscriptionService`, splash startup mutations,
  /// migrators, etc. all gate on the same signal without duplicating
  /// the helper. `SyncService._ensureSessionOpen` now delegates here.
  ///
  /// Test-only seam: when [debugCurrentUidResolverForTests] is non-null the
  /// uid is resolved through it instead of `SupabaseService` (which cannot be
  /// initialised in a pure-VM unit test). Mirrors the established
  /// `debugAuthUidResolverForTests` in guarded_box.dart. Production code MUST
  /// leave it null; reset it in tearDown.
  static Future<String?> ensureOpenedForCurrentSession() async {
    // OI-526 gap 1: while the sign-out wipe runs the session is being closed on
    // purpose; reopening it here would resurrect the boxes it is deleting.
    if (_sessionWipeRunning) return null;
    final userId = debugCurrentUidResolverForTests?.call() ??
        SupabaseService.instance.currentUser?.id;
    if (userId == null) return null;
    // OI-526 gap 3: owner == userId is not enough, a box may be closed. A root
    // in its repair cool-down counts as handled (no lock, no retry, no report).
    if (_currentOwnerFullId == userId &&
        (_hardeningOff || _closedRootsToRepair(userId).isEmpty)) {
      return userId;
    }
    try {
      await openForUser(userId);
    } catch (e, st) {
      debugPrint(
          '[HiveUserSession.ensureOpenedForCurrentSession] openForUser failed: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'ensure_session_open'));
      // Fall through — return the uid even on failure so callers can
      // attempt their work and surface a more specific error.
    }
    return userId;
  }

  /// Open the 7 user-scoped boxes for [userId]. Idempotent — calling
  /// twice with the same id is a no-op. Calling with a different id
  /// closes the previous user's boxes first.
  ///
  /// Throws [HiveError] if a box file is corrupted; caller should
  /// surface this as a fatal error and force the user to reinstall.
  ///
  /// APK Test #15.1 / Bug C — wrapped in [_sessionLock] so concurrent
  /// signOut/signUp callers can't interleave + race the static state.
  static Future<void> openForUser(String userId) async {
    await _sessionLock.synchronized(() => _openForUserLocked(userId));
  }

  /// Body of [openForUser] — runs while the [_sessionLock] is held.
  /// Internal callers that already hold the lock invoke this directly
  /// (no inner re-entry — `synchronized` is non-reentrant).
  static Future<void> _openForUserLocked(String userId) async {
    _refreshHardeningSwitch();
    if (_currentOwnerFullId == userId) {
      // OI-526 gap 3: the owner being set says nothing about the boxes. Reopen
      // exactly the closed ones (never deleting a box, never firing the owner
      // listenable or the singleton registry: nothing about the USER changed).
      if (!_hardeningOff && await _repairClosedBoxes(userId)) return;
      // APK Test #12.8 — surface the no-op so we can see how often
      // SyncService.restoreFromCloudForUser's defensive ensure (Test
      // #12.6) actually saves us. High no-op rate = boxes already open
      // (good). Low or zero = the defensive call is the only path
      // opening boxes (bug elsewhere).
      unawaited(ErrorTelemetry.logEvent('hive_session_reopen_noop',
          message: 'userId=${userId.substring(0, 8)}'));
      return;
    }
    _repairFailedAt.clear();
    if (_currentOwnerFullId != null) {
      // Already holding _sessionLock — call the inner variant directly.
      await _closeAllLocked();
    }

    // One-shot migration — copies pre-namespacing shared box contents
    // into the namespaced box on first sign-in after upgrade.
    await _migrateLegacySharedBoxes(userId);

    final hash = userId.replaceAll('-', '').substring(0, 8);
    // Obs 4 (cold-start perf): open all 7 user-scoped boxes in parallel,
    // mirroring the shared-box pattern already used in hive_service.dart
    // :77-82. No box here has a documented open-order dependency on
    // another — each box's adapter registration is independent.
    // §4.6 feature-flag protocol (platform-tier path, B-pass finding
    // 2026-09-20): `disable_parallel_hive_box_open` restores the exact
    // pre-Obs-4 sequential behavior verbatim, in case a device-specific
    // Hive/IO quirk makes concurrent opens of the 7 user-scoped boxes
    // unsafe in practice despite there being no documented open-order
    // dependency among them.
    bool disableParallelOpen = false;
    try {
      disableParallelOpen = HiveService.instance.configBox
              .get('disable_parallel_hive_box_open') ==
          true;
    } catch (e, st) {
      // configBox not yet initialised (very early cold start), OR — the
      // case this diagnose actually caught — a shared test-setup helper
      // whose HiveService singleton's `_initialized` flag outlived a
      // prior test's teardown (which really closed/deleted the box),
      // so this read is the first thing in the whole suite to touch
      // configBox from inside the ubiquitous openForUser path. Mirror
      // the migrationBox pattern above: fall through to the default
      // (parallel) behavior rather than let the read crash session open.
      debugPrint(
          '[HiveUserSession] configBox unavailable for parallel-open flag: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_user_session_config_box_unavailable'));
    }
    if (disableParallelOpen) {
      for (final root in userScopedBoxRoots) {
        await _openRoot(userId, root, recoverCorrupt: true);
      }
    } else {
      await Future.wait(userScopedBoxRoots.map(
          (r) => _openRoot(userId, r, recoverCorrupt: true)));
    }

    _currentOwnerHash = hash;
    _currentOwnerFullId = userId;
    _sessionOpenGeneration++;
    // APK Test #15.4 / B1 Layer B — mirror static field into listenable
    // so Riverpod providers re-emit. Mutated under _sessionLock.
    currentOwnerListenable.value = userId;

    // C-6 (audit-2026-05-11) — Cross-account guard, lifted from
    // splash_screen.dart where the `try/catch` swallowed the
    // `HiveUserSession not opened` throw on first launch and made the
    // guard a no-op. Now the check runs inside `openForUser` itself, so
    // every caller (auth_provider._ensureLocalUser, RestoringScreen,
    // SyncService defensive ensure) gets it for free.
    //
    // After opening the namespaced boxes for [userId], inspect the
    // user-scoped profile. If profile.id is present and mismatches
    // [userId], the namespaced files were populated by another account
    // (Android Auto Backup restore, dev-build copy, legacy migration
    // race). Clear all 7 boxes in place so the caller's downstream
    // restoreFromCloudForUser path starts from a clean slate.
    //
    // The heavier `auth_provider._ensureLocalUser` ClearResult check +
    // force-signOut path stays in place as a second layer for partial
    // failures.
    try {
      final userBoxName =
          namespacedBoxName(HiveService.userBoxName, userId);
      final box = Hive.box(userBoxName);
      final profile = box.get('profile');
      if (profile is Map) {
        final existingId = profile['id'] as String?;
        if (existingId != null && existingId != userId) {
          debugPrint(
              '[HiveUserSession] Cross-account guard fired: namespaced box for $hash contains profile.id=$existingId. Clearing all 7 boxes.');
          for (final root in userScopedBoxRoots) {
            final boxName = namespacedBoxName(root, userId);
            if (Hive.isBoxOpen(boxName)) {
              try {
                await Hive.box(boxName).clear();
              } catch (e, st) {
                // audit-2026-05-11 H-42 — telemetry pair.
                debugPrint(
                    '[HiveUserSession] cross-account clear $boxName failed: $e');
                unawaited(ErrorTelemetry.recordNonFatal(e, st,
                    reason: 'hive_user_session_cross_account_clear'));
              }
            }
          }
          final foundPrefix = existingId.length >= 8
              ? existingId.substring(0, 8)
              : existingId;
          unawaited(ErrorTelemetry.logEvent(
              'hive_cross_account_guard_fired',
              message: 'expected=$hash found=$foundPrefix'));
        }
      }
    } catch (e, st) {
      // Guard must never throw — log and continue so the session is
      // usable. The auth_provider second-layer check will catch any
      // mismatch we missed.
      debugPrint('[HiveUserSession] cross-account guard error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_cross_account_guard_error'));
    }

    debugPrint('[HiveUserSession] opened 7 boxes for user $hash');
    // APK Test #12.8 — successful open event so we can verify the
    // bootstrap order: every cold start should produce auth_user_ensured
    // → hive_session_opened → restore_started.
    unawaited(ErrorTelemetry.logEvent('hive_session_opened',
        message: 'userId=$hash boxes=${userScopedBoxRoots.length}'));

    // Tech-debt audit 2026-05-20 / A7 — notify every registered singleton
    // that the user just changed so they can reset mutable in-memory
    // state before the next read. Runs AFTER the static owner fields +
    // listenable have flipped so callback bodies see the new owner.
    // closes-diagnose: 2026-05-21-singleton-lifecycle-A7-7a3e1c
    SingletonLifecycleRegistry.notifyUserChanged();
  }

  /// Opens one user-scoped box. First open ([recoverCorrupt] true) answers an
  /// open error by deleting the box file and opening it again, verbatim the
  /// old `openOne`. A repair ([recoverCorrupt] false) never deletes: it
  /// rethrows, and the caller reports and leaves the box closed (a repair only
  /// reacts to a box that is already closed; deleting would lose data, and on
  /// web `deleteBoxFromDisk` is the blocking `deleteDatabase`, diagnose 9d5d5e).
  static Future<void> _openRoot(String userId, String root,
      {required bool recoverCorrupt}) async {
    final boxName = namespacedBoxName(root, userId);
    try {
      await debugOpenBoxForTests?.call(boxName);
      await Hive.openBox(boxName);
    } catch (e, st) {
      if (!recoverCorrupt) rethrow;
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HiveUserSession] failed to open $boxName: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_user_session_open_box_corrupt'));
      await Hive.deleteBoxFromDisk(boxName);
      await Hive.openBox(boxName);
    }
  }

  /// Roots of [userId] whose box is closed and not in its repair cool-down.
  /// A query: it never mutates (Gate `check_cqrs_query_naming`).
  static List<String> _closedRootsToRepair(String userId) {
    final now = nowWall();
    final todo = <String>[];
    for (final root in userScopedBoxRoots) {
      if (Hive.isBoxOpen(namespacedBoxName(root, userId))) continue;
      final failed = _repairFailedAt[root];
      if (failed != null) {
        // A clock stepped back gives a negative age: the rest is over, never
        // a block until the clock catches up.
        final age = now.difference(failed);
        if (!age.isNegative && age < _repairCooldown) continue;
      }
      todo.add(root);
    }
    return todo;
  }

  /// Reopens the closed boxes of the CURRENT owner. Returns true when it had
  /// something to repair. Runs under [_sessionLock]; never calls `openForUser`.
  static Future<bool> _repairClosedBoxes(String userId) async {
    final todo = _closedRootsToRepair(userId);
    if (todo.isEmpty) return false;
    var repaired = 0;
    for (final root in todo) {
      try {
        await _openRoot(userId, root, recoverCorrupt: false);
        _repairFailedAt.remove(root);
        repaired++;
      } catch (e, st) {
        _repairFailedAt[root] = nowWall();
        debugPrint('[HiveUserSession] repair open of $root failed: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'hive_user_session_repair_open'));
      }
    }
    unawaited(ErrorTelemetry.logEvent('hive_session_reopen_repaired',
        message: 'userId=${userId.substring(0, 8)} repaired=$repaired '
            'failed=${todo.length - repaired}'));
    return true;
  }

  /// Test #10.1 — `migrationBox` flag key for the one-shot legacy
  /// box migration. Stored in `migrationBox` (NEVER cleared) so the
  /// migration can't re-run and re-leak data from a stale legacy
  /// shared `userBox`/`workoutBox`/etc. into a fresh user's
  /// namespaced box.
  static const String _legacyMigrationFlagKey =
      'legacy_shared_box_migration_v1_done';

  /// One-shot migration: if a pre-namespacing shared box exists for any
  /// user-scoped root AND the per-user namespaced box for [userId]
  /// doesn't already have data, copy contents over and delete the
  /// shared box.
  ///
  /// Test #10.1 — Now gated by a `migrationBox` flag so it runs at most
  /// ONCE per device lifetime. Previously ran on every `openForUser`
  /// call; if the legacy box ever survived (silent delete failure),
  /// every subsequent fresh-user signup would re-copy that legacy data
  /// into the new user's namespaced box → cross-account leak.
  ///
  /// Skipped silently if the shared box is empty or fails to open.
  static Future<void> _migrateLegacySharedBoxes(String userId) async {
    // Gate on migrationBox so the flag survives clearAllData()
    // (which clears configBox but NOT migrationBox).
    try {
      final migBox = HiveService.instance.migrationBox;
      if (migBox.get(_legacyMigrationFlagKey) == true) {
        return;
      }
    } catch (e, st) {
      // migrationBox not yet initialised (very early cold start).
      // Fall through and let the migration run; it'll set the flag
      // at the end if migrationBox is available by then.
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HiveUserSession] migrationBox unavailable: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_user_session_migration_box_unavailable'));
    }

    for (final root in userScopedBoxRoots) {
      final namespaced = namespacedBoxName(root, userId);
      try {
        // If namespaced already has any keys, migration already ran for
        // this user OR they signed in fresh post-namespacing. Skip.
        if (Hive.isBoxOpen(namespaced)) {
          if (Hive.box(namespaced).keys.isNotEmpty) continue;
        }

        // Try to open the legacy shared box. If it doesn't exist on
        // disk, openBox creates an empty one — check keys count and
        // delete-empty if so.
        final legacy = await Hive.openBox(root);
        if (legacy.keys.isEmpty) {
          await legacy.close();
          await Hive.deleteBoxFromDisk(root);
          continue;
        }

        // Open namespaced (creates if needed), copy every key/value,
        // close + delete legacy.
        final dest = Hive.isBoxOpen(namespaced)
            ? Hive.box(namespaced)
            : await Hive.openBox(namespaced);
        for (final key in legacy.keys) {
          await dest.put(key, legacy.get(key));
        }
        await legacy.close();
        await Hive.deleteBoxFromDisk(root);
        debugPrint(
          '[HiveUserSession] migrated $root → $namespaced (${dest.keys.length} keys)',
        );
      } catch (e, st) {
        // audit-2026-05-11 H-42 — telemetry pair.
        debugPrint('[HiveUserSession] migration $root failed: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'hive_user_session_migrate_legacy_box'));
        // Non-fatal — fresh start, cloud has the data anyway.
      }
    }

    // Test #10.1 — set the run-once flag so this never runs again on
    // this device, even after sign-out / cross-account guard / etc.
    // Stored in `migrationBox` which is NEVER cleared by clearAllData.
    try {
      await HiveService.instance.migrationBox
          .put(_legacyMigrationFlagKey, true);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HiveUserSession] failed to set legacy migration flag: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_user_session_set_legacy_migration_flag'));
      // If we can't set the flag, the migration may re-run next time.
      // The migration body itself is idempotent for already-migrated
      // users (the `if (legacy.keys.isEmpty) … delete + continue` arm
      // handles the no-op path), so re-running is safe — just wasteful.
    }
  }

  /// Close + clear references to all user-scoped boxes. Files remain
  /// on disk (use `clearAllDataForCurrentUser` to delete contents).
  ///
  /// APK Test #15.1 / Bug C — public API serializes via [_sessionLock].
  static Future<void> closeAll() async {
    await _sessionLock.synchronized(_closeAllLocked);
  }

  static Future<void> _closeAllLocked() async {
    if (_currentOwnerFullId == null) return;
    final id = _currentOwnerFullId!;
    final closedHash = _currentOwnerHash;
    try {
      for (final root in userScopedBoxRoots) {
        await debugTeardownStepHookForTests?.call(root);
        final boxName = namespacedBoxName(root, id);
        // OI-526 gap 3 (S1): one box that throws on close must not leave the
        // owner set over the boxes already closed. Reported once per box.
        try {
          await debugCloseBoxForTests?.call(boxName);
          if (Hive.isBoxOpen(boxName)) {
            await Hive.box(boxName).close();
          }
        } catch (e, st) {
          debugPrint('[HiveUserSession] failed to close $boxName: $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'hive_user_session_close_box'));
        }
      }
    } finally {
      _currentOwnerHash = null;
      _currentOwnerFullId = null;
      // APK Test #15.4 / B1 Layer B — mirror cleared state.
      currentOwnerListenable.value = null;
    }
    _repairFailedAt.clear();
    debugPrint('[HiveUserSession] closed all user-scoped boxes');
    // APK Test #12.8 — close event so we can detect close-races
    // (close fires while a sync is inflight → GuardedBox auto-open
    // fallback fires; we want to see the close timing).
    unawaited(ErrorTelemetry.logEvent('hive_session_closed',
        message: 'userId=${closedHash ?? "?"}'));

    // Tech-debt audit 2026-05-20 / A7 — sign-out is a user change too;
    // every registered singleton must drop cached state so the next
    // sign-in starts from a clean slate.
    SingletonLifecycleRegistry.notifyUserChanged();
  }

  /// Delete every user-scoped box file for the **current** user.
  /// Used by signOut so leftover bytes can't surface on next sign-in.
  /// Android and iOS delete the box files. Web empties each box and keeps its
  /// (empty) database: see [_wipeBoxWithoutDelete].
  ///
  /// OI-526 gap 1: the owner, its hash and [currentOwnerListenable] are cleared
  /// BEFORE the first box is closed (unless the kill switch
  /// [hardeningSwitchKey] is set), and [isSessionWipeRunning] is true until the
  /// loop ends, so no reader sees "owner set, box gone".
  ///
  /// APK Test #15.1 / Bug C — public API serializes via [_sessionLock].
  ///
  /// OI-526 gap 2: [stillCurrent] (null = always proceed) is evaluated INSIDE
  /// the lock, after the owner-null early return; false returns without wiping
  /// (a sign-in that landed while this wipe waited for the lock owns the
  /// session now). It takes no lock, so it cannot deadlock.
  static Future<void> deleteAllFilesForCurrentUser(
      {bool Function()? stillCurrent}) async {
    await _sessionLock.synchronized(
        () => _deleteAllFilesForCurrentUserLocked(stillCurrent));
  }

  static Future<void> _deleteAllFilesForCurrentUserLocked(
      bool Function()? stillCurrent) async {
    if (_currentOwnerFullId == null) return;
    _refreshHardeningSwitch();
    if (stillCurrent != null && !_hardeningOff) {
      var proceed = true;
      try {
        proceed = stillCurrent();
      } catch (_) {
        proceed = true; // fail open: the teardown must still run
      }
      if (!proceed) {
        // No uid in the message: the event is posted under whoever is signed
        // in now, which is the user this wipe stood down for.
        unawaited(ErrorTelemetry.logEvent('hive_session_wipe_superseded'));
        return;
      }
    }
    final id = _currentOwnerFullId!;
    final failures = _wipeFailures[id] = {};
    final wipeInPlace = _isWeb;
    // OI-526 gap 1: clear the owner, the hash and the listenable BEFORE the
    // first close, and mark the wipe, so no reader sees "owner set, box gone"
    // (Box not found; the token-guarded providers only flip to '<anon>' when
    // the listenable goes null). The readers that could reopen the session or
    // write to a shared box meanwhile consult [isSessionWipeRunning]. The
    // switch restores the old order (owner cleared after the loop).
    final ownerFirst = !_hardeningOff;
    try {
      if (ownerFirst) {
        // The flag goes up FIRST: a listener of the listenable that runs
        // synchronously on the null below must already see the wipe. It sits
        // inside the try so a throw here can never leave the flag raised.
        _sessionWipeRunning = true;
        _currentOwnerHash = null;
        _currentOwnerFullId = null;
        currentOwnerListenable.value = null;
      }
      for (final root in userScopedBoxRoots) {
        await debugTeardownStepHookForTests?.call(root);
        final boxName = namespacedBoxName(root, id);
        if (wipeInPlace) {
          if (!await _wipeBoxWithoutDelete(root, boxName)) failures.add(root);
          continue;
        }
        try {
          await debugCloseBoxForTests?.call(boxName);
          if (Hive.isBoxOpen(boxName)) {
            await Hive.box(boxName).close();
          }
          await Hive.deleteBoxFromDisk(boxName);
        } catch (e, st) {
          failures.add(root);
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[HiveUserSession] failed to delete $boxName: $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'hive_user_session_delete_box_file'));
        }
      }
    } finally {
      _sessionWipeRunning = false;
    }
    _repairFailedAt.clear();
    _currentOwnerHash = null;
    _currentOwnerFullId = null;
    // APK Test #15.4 / B1 Layer B — mirror cleared state.
    currentOwnerListenable.value = null;

    // Tech-debt audit 2026-05-20 / A7 — this teardown is a user change
    // (sign-out, or the ownership handler in main.dart); reset every
    // registered singleton's in-memory cache too.
    SingletonLifecycleRegistry.notifyUserChanged();
  }

  /// Empties [boxName] and closes it, WITHOUT deleting its database.
  ///
  /// Web only. There `Hive.deleteBoxFromDisk` is IndexedDB `deleteDatabase`,
  /// which waits until every other connection to that database closes. A second
  /// tab of the app therefore held sign-out until it was closed, and the
  /// pending delete also stalled `openBox` in reloaded or new tabs (OI-526,
  /// reproduced on the live web app 2026-11-30). A clear is an ordinary
  /// transaction and does not wait for other connections.
  ///
  /// A box that is not open is opened first, so it is emptied too. The second
  /// attempt runs only when the first threw; it reopens the box, so it gets a
  /// new database connection. When both throw, that box KEEPS its data and the
  /// caller carries on, told by false. A delete is never the fallback: it is
  /// what blocks.
  static Future<bool> _wipeBoxWithoutDelete(String root, String boxName) async {
    Object? lastError;
    StackTrace? lastStack;
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final box = Hive.isBoxOpen(boxName)
            ? Hive.box(boxName)
            : await Hive.openBox(boxName);
        try {
          await debugBeforeWebWipeClear?.call(root);
          await box.clear();
        } finally {
          await box.close();
        }
        return true;
      } catch (e, st) {
        // Reported once, below, and only when both attempts failed.
        lastError = e;
        lastStack = st;
      }
    }
    debugPrint('[HiveUserSession] could not wipe $boxName: $lastError');
    unawaited(ErrorTelemetry.recordNonFatal(lastError!, lastStack,
        reason: 'hive_user_session_web_wipe_box'));
    return false;
  }
}
