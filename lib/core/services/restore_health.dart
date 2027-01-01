import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'error_telemetry.dart';
import 'hive_service.dart';
import 'sync_flags.dart';

/// How one `restoreFromCloudForUser` run ended.
enum RestoreOutcome { success, partial, failed, cancelled }

/// The last full reload of [uid] was not complete.
@immutable
class RestoreIssue {
  const RestoreIssue({required this.uid, required this.failedOps, required this.whole});

  final String uid;
  final Set<String> failedOps;

  /// The run failed, or most of its critical steps did.
  final bool whole;
}

/// Why the last tap on Retry did not start a reload.
enum RestoreRetryNote { none, unreachable, tooSoon, running, inWorkout }

@immutable
class RestoreStatus {
  const RestoreStatus({
    this.issue,
    this.lastOkAt,
    this.retrying = false,
    this.note = RestoreRetryNote.none,
  });

  final RestoreIssue? issue;

  /// UTC. The last reload without a critical failure; null when unknown.
  final DateTime? lastOkAt;
  final bool retrying;
  final RestoreRetryNote note;
}

/// Whether the last full reload was complete, and when it may be tried again
/// (plan `docs/plans/restore-honest-result.md`).
///
/// A full reload is the heaviest thing the app does and the server is small, so
/// a retry never starts beside a running reload, asks the server with ONE
/// request first, and waits longer after each automatic attempt. In memory only:
/// a new launch reloads anyway. Knows neither `SyncService` nor any widget;
/// `app.dart` binds what it needs.
class RestoreHealth {
  /// The parameters are test seams.
  RestoreHealth({
    DateTime Function()? clock,
    double Function()? random,
    DateTime? Function()? readLastOk,
    void Function(DateTime at)? saveLastOk,
  })  : _clock = clock ?? DateTime.now,
        _random = random ?? Random().nextDouble,
        _readLastOk = readLastOk ?? _readFromBox,
        _saveLastOk = saveLastOk ?? _saveToBox {
    _roll = _random();
  }

  static final RestoreHealth instance = RestoreHealth();

  static const String lastOkKey = 'restore_last_ok_at';

  /// A run older than this no longer counts as running: a hung reload must not
  /// block every later one.
  static const Duration staleRun = Duration(minutes: 15);
  static const Duration manualGap = Duration(seconds: 30);
  static const List<Duration> autoGaps = [
    Duration(minutes: 10),
    Duration(minutes: 20),
    Duration(minutes: 40),
    Duration(hours: 1),
    Duration(hours: 6),
  ];

  /// This many of the eight critical steps failing reads as "couldn't refresh".
  static const int wholeFrom = 4;

  final DateTime Function() _clock;
  final double Function() _random;
  final DateTime? Function() _readLastOk;
  final void Function(DateTime at) _saveLastOk;

  final ValueNotifier<RestoreStatus> status = ValueNotifier(const RestoreStatus());

  Future<bool> Function()? _probe;
  Future<void> Function()? _restoreAndHeal;
  bool Function()? _busy;

  String? _owner;
  int _generation = 0;
  int _nextToken = 0;
  final Map<int, ({String? uid, DateTime at})> _running = {};
  DateTime? _lastEnd;
  int _autoAttempts = 0;
  bool _retrying = false;
  bool _firstOwed = false;
  Timer? _noteTimer;
  late double _roll;

  /// [busy]: true while a reload would be in the way (a workout is open).
  void bind({
    required Future<bool> Function() probe,
    required Future<void> Function() restoreAndHeal,
    required bool Function() busy,
  }) {
    _probe = probe;
    _restoreAndHeal = restoreAndHeal;
    _busy = busy;
  }

  bool get isRestoring {
    final now = _clock();
    return _running.values.any((run) => now.difference(run.at) < staleRun);
  }

  /// A full reload of [uid] starts. Hand the token to [end].
  int begin(String? uid) {
    final token = _nextToken++;
    _running[token] = (uid: uid, at: _clock());
    return token;
  }

  /// The run of [token] is over, however it ended ([outcome] null: it threw).
  /// Only a run that no account change ended ([ownerChanged]), and whose account
  /// is still the live one with its Hive boxes open, may say anything about it.
  void end(
    int token, {
    required String? liveUid,
    required String? ownerUid,
    required RestoreOutcome? outcome,
    Set<String> failedOps = const {},
  }) {
    final run = _running.remove(token);
    if (run == null) return;
    final uid = run.uid;
    _lastEnd = _clock();
    if (!SyncFlags.restoreHonestResultEnabled) return;
    if (uid == null || uid != liveUid || uid != ownerUid) return;
    switch (outcome) {
      case RestoreOutcome.success:
        _autoAttempts = 0;
        _firstOwed = false;
        _saveLastOk(_clock());
        _emit(issue: null);
      case RestoreOutcome.partial:
      case RestoreOutcome.failed:
        _firstOwed = false;
        _emit(
          issue: RestoreIssue(
            uid: uid,
            failedOps: Set.unmodifiable(failedOps),
            whole: outcome == RestoreOutcome.failed || failedOps.length >= wholeFrom,
          ),
        );
      case RestoreOutcome.cancelled:
      case null:
        break;
    }
  }

  /// The Hive boxes were opened for [owner], or closed (null). Runs of any other
  /// account can no longer report, also not after a return to that account. A run
  /// of [owner] or of the live user goes on: the reload at launch begins BEFORE
  /// it opens the boxes, and that opening arrives here, after the closing of a
  /// previous account's boxes when those were still open.
  void ownerChanged(String? owner, {required String? liveUid}) {
    _running.removeWhere((_, run) => run.uid != owner && run.uid != liveUid);
    if (owner == _owner) return;
    _owner = owner;
    _generation++;
    _lastEnd = null;
    _autoAttempts = 0;
    _retrying = false;
    _firstOwed = false;
    _noteTimer?.cancel();
    status.value = const RestoreStatus();
  }

  /// The app came back to the foreground.
  Future<void> onResumed() => _retry(manual: false);

  /// A new account has never had a complete reload: its first one is stopped on
  /// the way to onboarding, and whoever waits for "your own logs are on this
  /// phone" would wait until the next launch. Asked for at once, with every
  /// guard of a retry; one that cannot run now is tried when the app comes back.
  Future<void> firstReload() {
    _firstOwed = true;
    return _retry(manual: false, first: true);
  }

  /// The user tapped Retry.
  Future<void> retryNow() => _retry(manual: true);

  Future<void> _retry({required bool manual, bool first = false}) async {
    final probe = _probe;
    final restoreAndHeal = _restoreAndHeal;
    if (probe == null || restoreAndHeal == null) return;
    if (!SyncFlags.restoreHonestResultEnabled) return;
    if (status.value.issue == null && (manual || !_firstOwed)) return;
    if (_retrying) return;
    if (isRestoring) {
      if (manual) _say(RestoreRetryNote.running);
      return;
    }
    final sinceEnd = _lastEnd == null ? null : _clock().difference(_lastEnd!);
    if (manual) {
      if (sinceEnd != null && !sinceEnd.isNegative && sinceEnd < manualGap) {
        _say(RestoreRetryNote.tooSoon);
        return;
      }
    } else {
      if (!SyncFlags.restoreAutoRetryEnabled) return;
      // A clock set back must not stop the retries for good.
      if (!first && sinceEnd != null && !sinceEnd.isNegative && sinceEnd < _autoGap) return;
    }
    if (_isBusy) {
      if (manual) _say(RestoreRetryNote.inWorkout);
      return;
    }

    // Set before the first await, so a second tap or resume cannot pass the
    // checks above while the probe is still out.
    _retrying = true;
    final generation = _generation;
    var note = RestoreRetryNote.none;
    var result = 'restored';
    _emit(issue: status.value.issue);
    try {
      if (!await probe()) {
        result = 'unreachable';
        if (manual) note = RestoreRetryNote.unreachable;
        if (generation == _generation) _lastEnd = _clock();
      } else if (generation != _generation || isRestoring) {
        result = 'overtaken';
      } else {
        if (!manual) _autoAttempts++;
        await restoreAndHeal().timeout(staleRun);
        if (status.value.issue != null) result = 'still_incomplete';
      }
    } catch (e, st) {
      result = 'threw';
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'restore_retry_threw'));
    } finally {
      if (generation == _generation) {
        _retrying = false;
        _roll = _random();
        _say(note);
      }
      unawaited(ErrorTelemetry.logEvent('restore_retry',
          message: 'trigger=${manual ? 'manual' : first ? 'first' : 'auto'} result=$result'));
    }
  }

  /// +-30 %, rolled once per attempt: phones that failed together do not come
  /// back together, and asking again does not roll again.
  Duration get _autoGap {
    final base = autoGaps[min(_autoAttempts, autoGaps.length - 1)];
    return base * (0.7 + 0.6 * _roll);
  }

  /// A check that cannot answer counts as busy: a reload can wait.
  bool get _isBusy {
    try {
      return _busy?.call() ?? false;
    } catch (_) {
      return true;
    }
  }

  /// Answers a tap. The words go again once another tap would be accepted.
  void _say(RestoreRetryNote note) {
    _emit(issue: status.value.issue, note: note);
    if (note == RestoreRetryNote.none) return;
    _noteTimer = Timer(manualGap, () {
      if (!_retrying) _emit(issue: status.value.issue);
    });
  }

  void _emit({required RestoreIssue? issue, RestoreRetryNote note = RestoreRetryNote.none}) {
    _noteTimer?.cancel();
    status.value = RestoreStatus(
      issue: issue,
      lastOkAt: issue == null ? null : _readLastOk(),
      retrying: _retrying,
      note: note,
    );
  }

  static void _saveToBox(DateTime at) {
    try {
      unawaited(HiveService.instance.userBox
          .put(lastOkKey, at.toUtc().toIso8601String())
          .catchError((Object e, StackTrace st) => ErrorTelemetry.recordNonFatal(
              e, st, reason: 'restore_last_ok_write')));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'restore_last_ok_write'));
    }
  }

  static DateTime? _readFromBox() {
    try {
      final raw = HiveService.instance.userBox.get(lastOkKey);
      return raw is String ? DateTime.tryParse(raw) : null;
    } catch (_) {
      return null; // the box is closed: the banner then names no time
    }
  }
}
