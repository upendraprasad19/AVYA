import 'dart:async';

import 'package:flutter/foundation.dart';

import 'restore_health.dart';

/// `configBox`: this phone holds the user's data, so the logo screen is short.
/// Written after a full reload; sign-out clears the box.
const String kDataOnDeviceKey = 'splash_data_on_device';

/// What became of the full reload an app start waits for.
enum LaunchReloadEnd {
  /// Nobody started one in time, or nobody is going to.
  never,
  cancelled,

  /// Still running long after any limit of its own.
  tooLong,

  /// It ended without a success; what it brought has landed.
  incomplete,
  success,
}

/// One full reload of one account.
class LaunchReloadRun<R extends Object> {
  LaunchReloadRun._(this.uid, this.startedAt, this.session);

  final String uid;
  final DateTime startedAt;

  /// The number of the Hive session it writes into; null: nobody asks.
  final int? session;
  final Completer<R> _done = Completer<R>();
  RestoreOutcome? _outcome;
  DateTime? _endedAt;

  /// Never an error: a run that threw ends with the caller's failed result.
  Future<R> get result => _done.future;
}

/// One full reload per app opening (scale phase 4a-2,
/// `docs/plans/scale4-startup-sync.md`).
///
/// At a cold start `checkAndSync` and `/restoring` used to read the same tables
/// side by side. Now the first waits here for the second. In memory only, one
/// record per account. Knows neither `SyncService` nor any widget.
class LaunchReload<R extends Object> {
  LaunchReload({
    required RestoreOutcome Function(R result) outcomeOf,
    DateTime Function()? clock,
  })  : _outcomeOf = outcomeOf,
        _clock = clock ?? _steady;

  /// Not the phone's clock: that one may jump while the app starts, and a jump
  /// back would hold a waiter for as long.
  static final DateTime _began = DateTime.now();
  static final Stopwatch _since = Stopwatch()..start();
  static DateTime _steady() => _began.add(_since.elapsed);

  /// `/restoring` follows the logo screen; counted from [expect].
  static const Duration beginWithin = Duration(seconds: 15);

  /// Longer than the reload's own limits (the function's 120 s, then the single
  /// reads), so reaching it means that something hangs.
  static const Duration endWithin = Duration(minutes: 5);

  /// `/splash` can mount again in one process: an old success says nothing then.
  static const Duration remembered = Duration(minutes: 10);

  final RestoreOutcome Function(R result) _outcomeOf;
  final DateTime Function() _clock;

  String? _expected;
  DateTime? _expectedAt;
  final Map<String, LaunchReloadRun<R>> _runs = {};
  Completer<void> _change = Completer<void>();

  /// The start of the app is about to begin a full reload of [uid]. A run that
  /// already began or ended stays known.
  void expect(String uid) {
    _expected = uid;
    _expectedAt = _clock();
  }

  /// The app went somewhere that reloads nothing.
  void withdraw() {
    if (_expected == null) return;
    _expected = null;
    _changed();
  }

  /// A full reload of [uid] begins. Hand the run to [end].
  LaunchReloadRun<R> started(String uid, {int? session}) {
    final run = LaunchReloadRun<R>._(uid, _clock(), session);
    _runs[uid] = run;
    return run;
  }

  /// [run] is over, with everything that belongs to it.
  void end(LaunchReloadRun<R> run, R result) {
    if (run._done.isCompleted) return;
    run._outcome = _outcomeOf(result);
    run._endedAt = _clock();
    run._done.complete(result);
    _changed();
  }

  /// The run a second caller may share. Not one that hangs: whoever joined it
  /// would hang too. Nor one of another [session]: a sign-out in between emptied
  /// the boxes, and what that run had brought by then went with them (OI-744).
  LaunchReloadRun<R>? running(String uid, {int? session}) {
    final run = _runs[uid];
    if (run == null || run._outcome != null || run.session != session) {
      return null;
    }
    return _clock().difference(run.startedAt) < RestoreHealth.staleRun ? run : null;
  }

  /// Everything about another account than [liveUid] goes. The boxes of the
  /// expected account open AFTER [expect], and that arrives here too.
  void accountChanged(String? liveUid) {
    _runs.removeWhere((uid, _) => uid != liveUid);
    if (_expected != liveUid) _expected = null;
    _changed();
  }

  /// Whether there is anything to wait for.
  bool knows(String uid) => _expected == uid || _known(uid) != null;

  /// Waits for the reload of [uid].
  Future<LaunchReloadEnd> settled(String uid) async {
    while (true) {
      final run = _known(uid);
      final Duration left;
      if (run != null) {
        switch (run._outcome) {
          case RestoreOutcome.success:
            return LaunchReloadEnd.success;
          case RestoreOutcome.partial:
          case RestoreOutcome.failed:
            return LaunchReloadEnd.incomplete;
          case RestoreOutcome.cancelled:
            return LaunchReloadEnd.cancelled;
          case null:
            left = endWithin - _clock().difference(run.startedAt);
            if (left <= Duration.zero) return LaunchReloadEnd.tooLong;
        }
      } else {
        if (_expected != uid) return LaunchReloadEnd.never;
        left = beginWithin - _clock().difference(_expectedAt!);
        if (left <= Duration.zero) return LaunchReloadEnd.never;
      }
      await _change.future.timeout(left, onTimeout: () {});
    }
  }

  LaunchReloadRun<R>? _known(String uid) {
    final run = _runs[uid];
    final endedAt = run?._endedAt;
    if (endedAt != null && _clock().difference(endedAt) > remembered) return null;
    return run;
  }

  void _changed() {
    final change = _change;
    _change = Completer<void>();
    change.complete();
  }

  @visibleForTesting
  void reset() {
    _expected = null;
    _runs.clear();
    _changed();
  }
}
