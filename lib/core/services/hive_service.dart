import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'error_telemetry.dart';
import 'guarded_box.dart';
import 'hive_user_session.dart';

/// Singleton service that manages all Hive boxes.
///
/// Registers adapters and opens all 10 boxes on app startup.
/// All reads/writes go through Hive first (offline-first architecture).
///
/// Also implements [WidgetsBindingObserver] to trigger periodic
/// `box.compact()` on app pause (added 2026-04-18 per audit H1).
/// Hive's underlying file is append-only — deletes and overwrites leave
/// "dead" bytes that can inflate box size 30-60% over months of use.
/// Compaction rewrites the file, keeping only live entries. Gated at
/// once per 7 days via `configBox['last_compact_at']` to avoid
/// compacting on every short background → foreground cycle.
class HiveService with WidgetsBindingObserver {
  HiveService._();
  static final HiveService _instance = HiveService._();
  static HiveService get instance => _instance;

  bool _initialized = false;

  /// Whether [init] has completed successfully.
  bool get isInitialized => _initialized;

  /// All box names used by the app.
  static const String userBoxName = 'userBox';
  static const String workoutBoxName = 'workoutBox';
  static const String nutritionBoxName = 'nutritionBox';
  static const String healthBoxName = 'healthBox';
  static const String exerciseBoxName = 'exerciseBox';
  static const String foodBoxName = 'foodBox';
  static const String customBoxName = 'customBox';
  static const String coachBoxName = 'coachBox';
  static const String syncBoxName = 'syncBox';
  static const String configBoxName = 'configBox';
  static const String notificationsBoxName = 'notificationsBox';

  /// Test #10.1 hotfix — shared box for one-shot migration flags that
  /// MUST survive `clearAllData()` (sign-out / cross-account guard).
  /// Holds `legacy_migration_v1_done`, `config_to_user_migration_v1_done`,
  /// and any future device-lifetime gates. NEVER cleared.
  static const String migrationBoxName = 'migrationBox';

  /// Batch M2a (G13): the WEB cache of exercise animations, a Hive LazyBox of blobs (up to 60 MB). Deliberately NOT named
  /// `...BoxName` and NOT in [_sharedBoxNames], [_compactableBoxNames] or any wipe list: the box is a droppable device cache that
  /// survives sign-out by design (design call C8), and the box-coverage contract only treats `...BoxName` constants as boxes.
  static const String mediaBlobStoreName = 'exerciseMediaBlobs';

  /// Shared boxes — opened by `init()` before runApp. Available to all
  /// users / no users.
  static const List<String> _sharedBoxNames = <String>[
    exerciseBoxName,
    foodBoxName,
    syncBoxName,
    configBoxName,
    migrationBoxName,
  ];

  /// User-scoped boxes — opened by `HiveUserSession.openForUser(id)`
  /// AFTER auth resolves. Each gets a `_<8hex>` namespace suffix.
  // ignore: unused_field
  static const List<String> _userScopedBoxNames = <String>[
    userBoxName,
    workoutBoxName,
    nutritionBoxName,
    healthBoxName,
    customBoxName,
    coachBoxName,
    notificationsBoxName,
  ];

  Future<void> init() async {
    if (_initialized) return;
    await Hive.initFlutter();
    // audit-2026-05-11 Phase 8 (Hermes perf) — open the shared boxes
    // in parallel. Each `Hive.openBox` is mostly file I/O, so a
    // sequential loop serialised 5-9 disk reads where they could
    // overlap. Saving: 150-300 ms cold-start on typical devices.
    // Each open already has its own try/recover via `_safeOpenBox`.
    await Future.wait(_sharedBoxNames.map(_safeOpenBox));
    WidgetsBinding.instance.addObserver(this);
    _initialized = true;
  }

  /// Batch M2a: opens the web animation cache. Returns null when not web (the native cache is files), when the open times out,
  /// or when it fails for good. It NEVER throws and never delays [init]: it is NOT called from [init]; the web byte store
  /// calls it lazily on first use, so a blocked IndexedDB cannot cause a white screen. This is a recorded deviation from root
  /// rule 3 ("open all boxes before runApp"), justified because the box is a droppable cache.
  ///
  /// On an open ERROR (not on a timeout) it deletes the box once, under the same timeout (another tab holding the IndexedDB
  /// connection can block a delete for ever), and reopens once: values of up to 1 MB make a kill mid-write much likelier than
  /// for the small boxes, and without the repair one corrupt open would leave the web build session-only for good (the
  /// [_safeOpenBox] precedent). An open error on a healthy box, such as a blocked IndexedDB, also costs the cached files:
  /// accepted, it is a droppable cache. [isWeb], [opener], [deleter] and [timeout] are test seams.
  static Future<LazyBox?> openMediaBlobBox({
    bool? isWeb,
    Future<LazyBox> Function(String name)? opener,
    Future<void> Function(String name)? deleter,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (!(isWeb ?? kIsWeb)) return null;
    final open = opener ?? ((String name) => Hive.openLazyBox(name));
    final remove = deleter ?? ((String name) => Hive.deleteBoxFromDisk(name));
    // A bare `Future<LazyBox>.timeout(..., onTimeout: () => null)` does not type-check, hence the `then<LazyBox?>`.
    Future<LazyBox?> attempt() =>
        open(mediaBlobStoreName).then<LazyBox?>((b) => b).timeout(timeout, onTimeout: () => null);
    try {
      return await attempt();
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'hive_service_open_media_blob_box')
          .catchError((Object _) {}));
      try {
        await remove(mediaBlobStoreName).timeout(timeout);
        return await attempt();
      } catch (e2, st2) {
        unawaited(ErrorTelemetry.recordNonFatal(e2, st2, reason: 'hive_service_open_media_blob_box_retry')
            .catchError((Object _) {}));
        return null;
      }
    }
  }

  // ── Lifecycle-driven compaction ──────────────────────────────

  /// Boxes that see frequent writes/deletes and benefit most from compact.
  /// exerciseBox + foodBox are seed-only (ship with the APK, barely
  /// mutated) so we skip them — pure waste of CPU.
  static const List<String> _compactableBoxNames = [
    userBoxName,
    workoutBoxName,
    nutritionBoxName,
    healthBoxName,
    customBoxName,
    coachBoxName,
    syncBoxName,
    notificationsBoxName,
    // configBox stays excluded — tiny and we store `last_compact_at`
    // there, which would churn the compaction state itself.
  ];

  /// Minimum interval between compact passes. Runs at most once per week
  /// even if the user pauses the app dozens of times in between.
  static const Duration _compactInterval = Duration(days: 7);

  /// Key in `configBox` holding the last successful compact timestamp.
  static const String _lastCompactKey = 'last_compact_at';

  /// H1a (Unit H, 2026-06-27) — optional hook fired on `AppLifecycleState.paused`
  /// so a higher layer (SyncService) can flush owed work when the app
  /// backgrounds. Injected (rather than imported) to avoid a storage→sync
  /// layering inversion; SyncService wires it in its constructor. Best-effort.
  void Function()? onAppPaused;

  /// The app or its web tab is out of sight. Flutter web never sends `paused`;
  /// on a phone this comes just before it (scale phase 2b).
  void Function()? onAppHidden;

  /// OI-348 Landing 1a-ii (§4.9) — optional hook fired on
  /// `AppLifecycleState.resumed`; SyncService pulls meals from other devices
  /// there (throttled by SyncService itself). Injected for the same layering
  /// reason as [onAppPaused].
  void Function()? onAppResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Compact on `paused` — the app is still in memory but the user has
    // left it. Safe window to do background IO. We specifically skip
    // `detached` (app's about to be killed; no point starting work).
    if (state == AppLifecycleState.paused) {
      _maybeCompact();
      onAppPaused?.call();
    } else if (state == AppLifecycleState.hidden) {
      onAppHidden?.call();
    } else if (state == AppLifecycleState.resumed) {
      onAppResumed?.call();
    }
  }

  /// Runs `box.compact()` on the mutation-heavy boxes if >= 7 days since
  /// the last pass. Fire-and-forget — never blocks caller. Errors are
  /// logged but swallowed (a failed compact is harmless).
  Future<void> _maybeCompact() async {
    if (!_initialized) return;
    try {
      final cfg = configBox;
      final lastStr = cfg.get(_lastCompactKey) as String?;
      if (lastStr != null) {
        final last = DateTime.tryParse(lastStr);
        if (last != null && DateTime.now().difference(last) < _compactInterval) {
          return;
        }
      }

      for (final name in _compactableBoxNames) {
        try {
          final ownerId = HiveUserSession.currentOwnerFullId;
          // User-scoped boxes only compact when a user is signed in.
          // Shared boxes (configBox excluded — see _compactableBoxNames
          // comment on line ~104) compact regardless.
          final isUserScoped = HiveUserSession.userScopedBoxRoots.contains(name);
          if (isUserScoped && ownerId == null) {
            continue;
          }
          final actualBoxName = isUserScoped
              ? HiveUserSession.namespacedBoxName(name, ownerId!)
              : name;
          if (!Hive.isBoxOpen(actualBoxName)) continue;
          await Hive.box(actualBoxName).compact();
        } catch (e, st) {
          // audit-2026-05-11 H-42 — telemetry pair.
          debugPrint('[HiveService._maybeCompact] $name: $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'hive_service_maybe_compact_box'));
        }
      }

      await cfg.put(_lastCompactKey, DateTime.now().toIso8601String());
      debugPrint('[HiveService] compact pass complete');
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HiveService._maybeCompact] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_service_maybe_compact'));
    }
  }

  /// Opens a Hive box safely.
  ///
  /// If the box is corrupted (e.g. app was killed mid-write), deletes it
  /// and opens a fresh empty box rather than crashing the app permanently.
  Future<Box> _safeOpenBox(String name) async {
    try {
      return await Hive.openBox(name);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HiveService._safeOpenBox] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'hive_service_safe_open_box'));
      await Hive.deleteBoxFromDisk(name);
      return await Hive.openBox(name);
    }
  }

  /// Returns a previously opened Hive box by name.
  ///
  /// Throws [StateError] if [init] has not been called.
  /// Throws [HiveError] if the box name is invalid.
  Box getBox(String name) {
    if (!_initialized) {
      throw StateError(
        'HiveService.init() must be called before accessing boxes.',
      );
    }
    return Hive.box(name);
  }

  // ── Convenience getters for each box ──────────────────────────
  //
  // Shared boxes (read-only seed + app-level config) resolve to a
  // single global box.
  Box get exerciseBox => getBox(exerciseBoxName);
  Box get foodBox => getBox(foodBoxName);
  Box get syncBox => getBox(syncBoxName);
  Box get configBox => getBox(configBoxName);

  /// Test #10.1 — one-shot migration flag store. Shared, never cleared.
  /// Use ONLY for device-lifetime gates (legacy box migration,
  /// config→user migration, etc.). NEVER store user data here.
  Box get migrationBox => getBox(migrationBoxName);

  // User-scoped boxes — now wrapped by GuardedBox for ownership
  // assertion on every operation. The Box getters return the raw
  // underlying box for backward compatibility with existing call
  // sites; the GuardedBox getters are preferred for new code.

  Box get userBox => userBoxGuarded.rawBox;
  Box get workoutBox => workoutBoxGuarded.rawBox;
  Box get nutritionBox => nutritionBoxGuarded.rawBox;
  Box get healthBox => healthBoxGuarded.rawBox;
  Box get customBox => customBoxGuarded.rawBox;
  Box get coachBox => coachBoxGuarded.rawBox;
  Box get notificationsBox => notificationsBoxGuarded.rawBox;

  GuardedBox<dynamic> get userBoxGuarded =>
      wrapUserScopedBox<dynamic>(userBoxName);
  GuardedBox<dynamic> get workoutBoxGuarded =>
      wrapUserScopedBox<dynamic>(workoutBoxName);
  GuardedBox<dynamic> get nutritionBoxGuarded =>
      wrapUserScopedBox<dynamic>(nutritionBoxName);
  GuardedBox<dynamic> get healthBoxGuarded =>
      wrapUserScopedBox<dynamic>(healthBoxName);
  GuardedBox<dynamic> get customBoxGuarded =>
      wrapUserScopedBox<dynamic>(customBoxName);
  GuardedBox<dynamic> get coachBoxGuarded =>
      wrapUserScopedBox<dynamic>(coachBoxName);
  GuardedBox<dynamic> get notificationsBoxGuarded =>
      wrapUserScopedBox<dynamic>(notificationsBoxName);

  /// Test-only hook. Marks the singleton as initialized after the test
  /// has opened the boxes itself with raw `Hive.openBox`. Avoids calling
  /// [init] (which routes through `Hive.initFlutter` + path_provider) in
  /// pure-VM unit tests. Production callers must use [init].
  @visibleForTesting
  void markInitializedForTests() {
    _initialized = true;
  }

  /// Static convenience wrapper for [markInitializedForTests].
  @visibleForTesting
  static void debugMarkInitializedForTests() =>
      _instance.markInitializedForTests();
}
