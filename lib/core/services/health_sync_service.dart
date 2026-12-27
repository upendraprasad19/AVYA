import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/imported_weigh_in.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/sleep_nights.dart';
import 'package:icanbefitter/core/services/steps_reread.dart';

/// Wraps the `health` package to sync data from Google Fit / Health Connect
/// (Android) or Apple HealthKit (iOS) into local Hive storage.
///
/// Data flows: Health Connect API -> Health package -> Hive healthBox
/// The BiometricNotifier reads from healthBox to display in the UI.
class HealthSyncService {
  HealthSyncService._();
  static final HealthSyncService instance = HealthSyncService._();

  Health? _health;

  /// Asked one by one: a user may allow the steps and leave the weight out, and
  /// asked together the two would then read as refused.
  bool _stepsAllowed = false;
  bool _weightAllowed = false;

  /// How long one answer of the phone may take. The next read waits for this one
  /// ([_syncInFlight]), so an answer that never comes must end.
  @visibleForTesting
  static Duration answerWithin = const Duration(seconds: 10);

  /// When the phone last told today's steps, in this run of the app.
  DateTime? get stepsReadAt => _stepsReadAt;
  DateTime? _stepsReadAt;

  /// Whether the last [syncToHive] call had an answer for today's steps or
  /// stored last night's sleep.
  /// Checked by callers that need to invalidate UI providers afterward.
  bool get lastSyncWroteData => _lastSyncWroteData;
  bool _lastSyncWroteData = false;

  /// Supported data types to read from Health Connect / HealthKit.
  static const _types = [
    HealthDataType.STEPS,
    HealthDataType.WEIGHT,
  ];

  static final _permissions = _types.map((_) => HealthDataAccess.READ).toList();

  static const _readOne = [HealthDataAccess.READ];

  /// WARNING: Sleep is tracked SEPARATELY from [_types] on purpose. Health
  /// Connect treats sleep as its own permission; folding it into [_types] would
  /// ask for it in the window of the steps, and a "no" there would read as a
  /// "no" to all three. Sleep must fail soft, both ways.
  ///
  /// WARNING: SLEEP_SESSION, never SLEEP_ASLEEP. The plugin returns the whole
  /// session only for SLEEP_SESSION; every other sleep type matches individual
  /// STAGES, so a stageless session (manual entry, Google Fit import) or a
  /// granular tracker (light/deep/REM) yields ZERO points. Verified against
  /// health-13.3.1 HealthDataReader.handleSleepData + mapSleepStageToType.
  /// (iOS has no SLEEP_SESSION in dataTypeKeysIOS -- revisit at an iOS port.)
  ///
  /// Not const for the tests: off a phone the plugin has no SLEEP_SESSION.
  @visibleForTesting
  static List<HealthDataType> sleepTypes = const [HealthDataType.SLEEP_SESSION];

  /// Derived, never hardcoded: the plugin throws ArgumentError when the
  /// permissions list length differs from the types list length.
  static List<HealthDataAccess> get _sleepPermissions =>
      sleepTypes.map((_) => HealthDataAccess.READ).toList();

  bool _sleepPermissionGranted = false;

  /// Ensure the Health plugin is configured. Safe to call multiple times.
  /// On cold start, [_health] is null — this re-creates and configures it
  /// without re-triggering the permission dialog.
  void _ensureConfigured() {
    if (_health != null) return;
    _health = Health();
    _health!.configure();
    debugPrint('[HealthSync] Health plugin configured');
  }

  /// Request Health Connect / HealthKit permissions.
  /// Returns true if all requested permissions are granted.
  Future<bool> requestPermissions() async {
    // Unit 3 obs 2b: Health Connect / HealthKit have no web binding — calling
    // _ensureConfigured() (native Health()) on web dead-ends the CONNECT flow.
    if (kIsWeb) return false;
    try {
      _ensureConfigured();
      // True when at least one of the two is allowed; which one, the phone says.
      final some = await _health!.requestAuthorization(
        _types,
        permissions: _permissions,
      );
      debugPrint('[HealthSync] permissions granted: $some');
      return some;
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[HealthSync] requestPermissions error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_request_permissions'));
      return false;
    }
  }

  /// Whether steps or weight may be read, asked of the phone without a window;
  /// null when it did not answer.
  Future<bool?> isAllowed() async {
    if (kIsWeb) return false;
    try {
      _ensureConfigured();
      Future<bool> has(HealthDataType type) async {
        final answer = await _health!
            .hasPermissions([type], permissions: _readOne)
            .timeout(answerWithin);
        // An iPhone never says whether a read was allowed (null).
        return answer ?? defaultTargetPlatform == TargetPlatform.iOS;
      }

      _stepsAllowed = await has(HealthDataType.STEPS);
      _weightAllowed = await has(HealthDataType.WEIGHT);
      debugPrint('[HealthSync] allowed: steps=$_stepsAllowed '
          'weight=$_weightAllowed');
      return _stepsAllowed || _weightAllowed;
    } catch (e, st) {
      debugPrint('[HealthSync] isAllowed error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_quiet_permission_check'));
      return null;
    }
  }

  /// Fetch total steps for today from Health Connect: from the IST midnight of
  /// [wall] to [wall]. The caller names the row's day from the same instant.
  Future<int?> fetchStepsToday(DateTime wall) async {
    if (kIsWeb) return null; // Unit 3 obs 2b — native-only
    if (_health == null || !_stepsAllowed) {
      debugPrint('[HealthSync] fetchStepsToday skipped: health=${_health != null}, steps=$_stepsAllowed');
      return null;
    }
    try {
      final midnight = istMidnightUtc(wall);
      final steps = await _health!
          .getTotalStepsInInterval(midnight, wall)
          .timeout(answerWithin);
      debugPrint('[HealthSync] fetchStepsToday: $steps (midnight=$midnight, now=$wall)');
      return steps;
    } catch (e, st) {
      debugPrint('[HealthSync] fetchStepsToday error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_fetch_steps_today'));
      return null;
    }
  }

  /// The steps between two instants, for [StepsReread]; null when there is no
  /// answer. An error is left to the caller, which tells it once a pass.
  Future<int?> fetchStepsBetween(DateTime from, DateTime to) async {
    if (kIsWeb) return null; // native-only
    if (_health == null || !_stepsAllowed) return null;
    return _health!.getTotalStepsInInterval(from, to);
  }

  /// The sleep sessions between two instants, for [syncSleepNights]; null when
  /// there is no answer.
  ///
  /// WARNING: NEVER requests permission -- it only READS an already-granted
  /// one. Requesting here would fire a Health Connect dialog at cold launch
  /// with no user gesture, and re-fire every launch (the granted flag is
  /// in-memory on a singleton, so it resets each cold start); Android throttles
  /// repeated requests and then silently refuses, burning the grant. The ASK
  /// lives on an explicit user action -- see [requestSleepPermission].
  Future<List<SleepSession>?> fetchSleepSessions(
      DateTime from, DateTime to) async {
    if (kIsWeb) return null; // native-only, mirrors steps/weight
    try {
      // Idempotent and dialog-free. Needed because this runs ABOVE the
      // steps/weight permission block, which is the only other place the
      // plugin gets configured.
      _ensureConfigured();
      if (!_sleepPermissionGranted) {
        final has = await _health!
            .hasPermissions(sleepTypes, permissions: _sleepPermissions)
            .timeout(answerWithin);
        _sleepPermissionGranted = has == true;
        if (!_sleepPermissionGranted) {
          debugPrint(
              '[HealthSync] sleep permission absent - skipping (no prompt)');
          return null;
        }
      }
      final points = await _health!.getHealthDataFromTypes(
        startTime: from,
        endTime: to,
        types: sleepTypes,
      ).timeout(answerWithin);
      return [for (final p in points) (from: p.dateFrom, to: p.dateTo)];
    } catch (e, st) {
      debugPrint('[HealthSync] fetchSleepSessions error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_fetch_sleep'));
      return null;
    }
  }

  /// Fetches sleep ONLY, without touching the steps/weight permission path.
  ///
  /// WARNING: do NOT call syncToHive() for a sleep-only user action: it can
  /// write step and weight rows while health_sync_enabled is still false. The mirror of "a steps denial
  /// must not kill sleep" is "a sleep-only action must not reach steps".
  Future<bool> syncSleepOnly() async {
    if (kIsWeb) return false;
    try {
      return await syncSleepNights(fetchSleepSessions);
    } catch (e, st) {
      debugPrint('[HealthSync] syncSleepOnly error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_sleep_only'));
      return false;
    }
  }

  /// Requests the sleep permission. Call ONLY from an explicit user action
  /// (the Profile health-sync toggle, or the readiness sheet's sync nudge).
  Future<bool> requestSleepPermission() async {
    if (kIsWeb) return false;
    try {
      _ensureConfigured();
      _sleepPermissionGranted = await _health!
          .requestAuthorization(sleepTypes, permissions: _sleepPermissions);
      debugPrint(
          '[HealthSync] sleep permission granted=$_sleepPermissionGranted');
      return _sleepPermissionGranted;
    } catch (e, st) {
      debugPrint('[HealthSync] requestSleepPermission error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_request_sleep_permission'));
      return false;
    }
  }

  /// The latest weight of the days whose mean the targets follow, with the moment it was measured. An older one would
  /// stand outside that mean and move the targets alone.
  Future<ImportedWeight?> fetchLatestWeight() async {
    if (kIsWeb) return null; // Unit 3 obs 2b — native-only
    if (_health == null || !_weightAllowed) return null;
    try {
      final now = DateTime.now();
      final from = weightReadFrom(now);

      final data = await _health!.getHealthDataFromTypes(
        types: [HealthDataType.WEIGHT],
        startTime: from,
        endTime: now,
      ).timeout(answerWithin);

      return newestWeightOf(data);
    } catch (e, st) {
      debugPrint('[HealthSync] fetchLatestWeight error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_fetch_latest_weight'));
      return null;
    }
  }

  /// In-flight dedup guard (Unit 3a, OI-45 finding 4). [syncToHive] is
  /// called both on app launch AND when the health-sync toggle is turned on
  /// — on a slow device these can genuinely overlap (a launch-time sync
  /// still awaiting [fetchLatestWeight] when the user opens Settings and
  /// re-triggers via the toggle). The weight write below guards with a
  /// plain `existing == null` read-then-write, no lock — safe within ONE
  /// call (nothing else runs between the read and the `put`), but not
  /// across two independently-dispatched calls, where both can pass their
  /// own read before either reaches its write. A second concurrent caller
  /// now awaits the FIRST call's in-flight future instead of starting an
  /// independent, overlapping run.
  Future<void>? _syncInFlight;

  /// Never the system's permission window: that is [requestPermissions], and it
  /// needs a tap.
  Future<void> syncToHive() async {
    final inFlight = _syncInFlight;
    if (inFlight != null) return inFlight;
    final completer = Completer<void>();
    _syncInFlight = completer.future;
    // Round-2 review P1: in the common case (no concurrent follower ever
    // calls syncToHive() while this is in flight), nobody ever attaches a
    // listener to completer.future — the leader observes the real
    // success/failure via the try/catch below instead, through a SEPARATE
    // Future (this async function's own). An unlistened Future that later
    // has completeError() called on it is treated by Dart as an unhandled
    // error and reported a SECOND time to the current Zone (verified
    // empirically: runZonedGuarded's onError fires a duplicate for every
    // ordinary, non-concurrent sync failure) — in this app that means a
    // spurious extra FATAL Crashlytics report (main.dart's zone forwards to
    // FlutterError.onError -> recordFlutterFatalError) on top of whatever
    // the real caller already does. Attaching a no-op listener immediately
    // silences that duplicate report; Future listeners fan out rather than
    // consume, so a REAL follower awaiting this SAME future via
    // _syncInFlight still independently observes the real outcome below.
    unawaited(completer.future.catchError((_) {}));
    try {
      await _syncToHiveLocked();
      completer.complete();
    } catch (e, st) {
      // Round-1 review P2: completer.complete() was previously called
      // unconditionally in `finally`, regardless of whether the sync
      // succeeded. A deduped follower caller (one that got `return
      // inFlight` above) would then silently observe SUCCESS even when the
      // leader's sync actually threw — e.g. the Settings toggle handler
      // (biometric_sync_card.dart's onTap) landing behind an in-flight
      // launch-time sync that fails would believe it succeeded and never
      // record telemetry. Propagate the SAME error to every follower via
      // completeError, and rethrow so the leader's own caller sees it too.
      completer.completeError(e, st);
      rethrow;
    } finally {
      _syncInFlight = null;
    }
  }

  /// Fetches all supported health data and writes to Hive healthBox.
  /// Called on app launch (if enabled) and when the toggle is turned on.
  ///
  /// The phone is asked each time what it allows: a permission can be taken back
  /// in its settings while the app lives. When it says no, the switch goes off,
  /// so that Home shows CONNECT and not an old count.
  ///
  /// Callers MUST go through the public [syncToHive] wrapper, not this
  /// method directly — the wrapper is what closes the double-invocation gap.
  Future<void> _syncToHiveLocked() async {
    if (kIsWeb) return; // Unit 3 obs 2b — native-only; no-op on web
    _lastSyncWroteData = false;
    _readAt = DateTime.now();

    // Declared ABOVE the steps/weight permission gate so the sleep block below
    // can run regardless of it -- the two tracks must not be able to disable
    // each other in EITHER direction.
    final hive = HiveService.instance;
    final now = DateTime.now();

    // -- Sleep --------------------------------------------------
    // Feeds the readiness check-in's SLEEP axis. Runs BEFORE the steps/weight
    // gate: a steps denial must not kill sleep, just as a sleep denial must not
    // kill steps.
    if (await syncSleepOnly()) _lastSyncWroteData = true;

    final allowed = await isAllowed();
    if (allowed != true) {
      debugPrint('[HealthSync] syncToHive stopped: allowed=$allowed');
      if (allowed == false && isEnabled()) {
        await hive.configBox.delete('health_sync_enabled');
        _lastSyncWroteData = true; // the screens show another state now
      }
      return;
    }

    // ── Steps ────────────────────────────────────────────────
    // ONE instant for the day's name and its interval, read after the waits
    // above: a sync that crosses midnight must not write into yesterday's row.
    final stepsWall = nowWall();
    final todayStr = istDateStr(stepsWall);
    final steps = await fetchStepsToday(stepsWall);
    if (steps != null) {
      _stepsReadAt = stepsWall;
      _lastSyncWroteData = true;
      final stepKey = 'step_$todayStr';
      final row = hive.healthBox.get(stepKey);
      final stored = row is Map ? row['steps'] : null;
      // A day's count only grows. On the day of a new install the phone counts
      // from the new permission on, and the account's own row knows more.
      if (stored is! num || steps > stored) {
        // Write as a proper map entry so TodayStepsNotifier can find it
        // (it scans healthBox.values for maps with type == 'step_log').
        await hive.healthBox.put(stepKey, {
          'type': 'step_log',
          'date': todayStr,
          'steps': steps,
          'source': 'health_connect',
          'created_at': now.toUtc().toIso8601String(),
        });
        // Also keep legacy keys for backward compatibility
        await hive.healthBox.put('steps_today', steps);
        await hive.healthBox.put('steps_date', todayStr);
      }
      debugPrint('[HealthSync] synced steps: $steps for $todayStr');
    } else {
      debugPrint('[HealthSync] no steps data returned from Health Connect');
    }

    // ── Weight ───────────────────────────────────────────────
    final weight = await fetchLatestWeight();
    if (weight != null) await ImportedWeighIns.instance.take(weight);

    // OI-724: past days again, once a day. Not awaited: the splash waits for
    // this method. It never throws.
    unawaited(StepsReread.instance.run(fetchStepsBetween));
  }

  DateTime? _readAt;

  @visibleForTesting
  void debugLastReadForTests([DateTime? at]) => _readAt = at;

  /// Between two reads of [readAgain].
  static const Duration kReadAgainAfter = Duration(minutes: 1);

  /// OI-776: reads again when the user comes back to the app or opens the health
  /// sheet; a start of the app was the only read before. Never asks for a
  /// permission: the system's own window closes with a return to the app too.
  /// True when the screens must read again. Never throws.
  Future<bool> readAgain() async {
    if (kIsWeb) return false;
    try {
      if (!isEnabled()) return false;
      final last = _readAt;
      if (last != null && DateTime.now().difference(last).abs() < kReadAgainAfter) {
        return false;
      }
      await syncToHive();
      return _lastSyncWroteData;
    } catch (e, st) {
      debugPrint('[HealthSync] readAgain error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_read_again'));
      return false;
    }
  }

  /// Whether this phone has Health Connect (an iPhone always has its own).
  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      _ensureConfigured();
      return await _health!.isHealthConnectAvailable().timeout(answerWithin);
    } catch (e, st) {
      debugPrint('[HealthSync] isAvailable error: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'health_sync_is_available'));
      return true;
    }
  }

  /// Opens the store page of Health Connect.
  Future<void> install() async {
    if (kIsWeb) return;
    _ensureConfigured();
    await _health!.installHealthConnect();
  }

  /// Whether health sync is enabled in user config.
  static bool isEnabled() {
    return HiveService.instance.configBox.get('health_sync_enabled', defaultValue: false) as bool;
  }
}
