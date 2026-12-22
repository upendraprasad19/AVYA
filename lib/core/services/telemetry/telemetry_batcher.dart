import 'dart:async';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../utils/ist_date.dart';
import 'telemetry_event_kinds.dart';

/// Holds telemetry rows in Hive and sends them as ONE insert per batch.
///
/// Plan `docs/plans/scale1-telemetry-batching.md` 3.2. Every dependency is
/// injected, so this file imports no app service. It reports its own failures
/// only through [onInternalError], which must never lead back to [offer].
class TelemetryBatcher {
  TelemetryBatcher({
    required this.box,
    required this.enabled,
    required this.liveUserId,
    required this.hasFreshToken,
    required this.send,
    required this.sendRefusalNotice,
    required this.isHighPriority,
    required this.clean,
    required this.onInternalError,
    required this.fullLogging,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Box<dynamic> Function() box;
  final bool Function() enabled;
  final String? Function() liveUserId;
  final Future<bool> Function() hasFreshToken;
  final Future<void> Function(List<Map<String, dynamic>> rows) send;
  final Future<void> Function(String code) sendRefusalNotice;
  final bool Function(String opType) isHighPriority;
  final String Function(String raw) clean;
  final void Function(Object error, StackTrace stack) onInternalError;

  /// True while the founder's per-user switch is on (plan 3.5).
  final bool Function() fullLogging;
  final DateTime Function() _now;

  static const String storageKey = 'telemetry_batch_v1';
  static const String droppedOpType = 'telemetry_entries_dropped';
  static const int maxBatch = 50;
  static const int maxEntries = 200;
  static const int maxPerOpType = 20;
  static const int maxBytes = 64 * 1024;
  static const int dailyBudget = 1000;
  static const int dailyHighPriorityBudget = 5000;
  static const int maxRequestsPerFlush = 8;
  static const int refusalsBeforeNotice = 3;
  static const Duration maxAge = Duration(days: 7);
  static const Duration errorDelay = Duration(seconds: 30);
  static const Duration productDelay = Duration(minutes: 15);
  static const Duration flushFloor = Duration(seconds: 5);
  static const Duration sendTimeout = Duration(seconds: 20);
  static const Duration signOutLimit = Duration(seconds: 2);
  static const Duration firstBackoff = Duration(seconds: 30);
  static const Duration maxBackoff = Duration(minutes: 15);

  Timer? _errorTimer;
  Timer? _productTimer;
  Timer? _floorTimer;
  Timer? _backoffTimer;
  Duration _nextBackoff = firstBackoff;
  Future<void>? _inFlight;
  DateTime? _lastFlushAt;
  String? _lastUid;
  int _batchSize = maxBatch;
  int _refusals = 0;
  String? _noticeDay;

  /// Queues one row. False means "not taken": the caller runs its old path.
  /// Synchronous and total. A row dropped by a budget still returns true.
  /// [uid]: whose failure it is, when the caller awaited since it happened.
  bool offer({
    required String opType,
    required TelemetryKind kind,
    required String errorCode,
    required String? message,
    required int retryCount,
    required String clientVersion,
    required String platform,
    String? uid,
  }) {
    try {
      if (!enabled()) return false;
      final live = liveUserId();
      if (live == null) return false;
      _noteUser(live);
      final owner = uid ?? live;

      final now = _now().toUtc();
      final state = _read();
      final day = istDateStr(now);
      if (state.day != day) {
        state
          ..day = day
          ..used = 0
          ..usedHigh = 0;
      }
      final high = isHighPriority(opType);
      final over = high
          ? state.usedHigh >= dailyHighPriorityBudget
          : state.used >= dailyBudget;
      if (over) {
        state.dropped++;
        _write(state);
        return true;
      }
      high ? state.usedHigh++ : state.used++;

      state.entries.add(_entry(
        uid: owner,
        kind: kind,
        opType: _cut(clean(opType), 64),
        errorCode: _cut(clean(errorCode), 64),
        message: message == null ? null : _cut(clean(message), 2000),
        retryCount: retryCount.clamp(0, 1000),
        clientVersion: _cut(clientVersion, 32),
        platform: platform,
        at: now,
      ));
      _enforceCaps(state);
      _write(state);
      if (_inFlight == null && owner == live) _arm(kind, state, live);
      return true;
    } catch (e, st) {
      onInternalError(e, st);
      return false;
    }
  }

  /// Sends what the live user has queued. Never throws. [force] (background,
  /// sign-out) ignores an active backoff.
  Future<void> flush({bool force = false}) async {
    try {
      var waited = false;
      while (_inFlight != null) {
        waited = true;
        await _inFlight;
      }
      // Forced: go again, because the flush that just ended may have read the
      // queue before the last offer. Not after a failure.
      if (waited && (!force || _backoffTimer != null)) return;
      if (!enabled()) return;
      if (_backoffTimer != null && !force) return;
      final run = _flushOnce();
      _inFlight = run;
      try {
        await run;
      } finally {
        _inFlight = null;
      }
      final uid = liveUserId();
      if (uid == null || _backoffTimer != null) return;
      final state = _read();
      for (final kind in TelemetryKind.values) {
        if (state.entries.any((e) => e['uid'] == uid && e['kind'] == kind.name)) {
          _arm(kind, state, uid);
        }
      }
    } catch (e, st) {
      onInternalError(e, st);
    }
  }

  /// Sign-out: the wipe clears this queue, so send first, but never hold the
  /// sign-out longer than [signOutLimit].
  Future<void> flushBeforeWipe() =>
      flush(force: true).timeout(signOutLimit, onTimeout: () {});

  void dispose() {
    _cancelTimers();
    _backoffTimer?.cancel();
    _backoffTimer = null;
  }

  Future<void> _flushOnce() async {
    _cancelTimers();
    _backoffTimer?.cancel();
    _backoffTimer = null;
    _lastFlushAt = _now();
    _prepareForSend();
    for (var request = 0; request < maxRequestsPerFlush; request++) {
      final uid = liveUserId();
      if (uid == null) return;
      final batch = _read()
          .entries
          .where((e) => e['uid'] == uid)
          .take(_batchSize)
          .toList();
      if (batch.isEmpty) {
        _batchSize = maxBatch;
        return;
      }
      try {
        if (!await hasFreshToken()) return _backOff();
        await send([for (final e in batch) _row(e)]).timeout(sendTimeout);
        _remove(batch);
        _refusals = 0;
        _nextBackoff = firstBackoff;
      } catch (e) {
        switch (classifySendError(e)) {
          case TelemetrySendError.badData:
            if (batch.length > 1) {
              _batchSize = batch.length ~/ 2;
            } else {
              _remove(batch, dropped: 1);
              _batchSize = maxBatch;
            }
          case TelemetrySendError.userGone:
            final state = _read();
            state.entries.removeWhere((e) => e['uid'] == uid);
            _write(state);
            return;
          case TelemetrySendError.refused:
            _backOff();
            await _noteRefusal(e);
            return;
          case TelemetrySendError.transient:
            return _backOff();
        }
      }
    }
  }

  /// Ages entries out and turns the drop counter into a row of its own, which
  /// needs no budget and keeps its id across a resend.
  void _prepareForSend() {
    final uid = liveUserId();
    if (uid == null) return;
    final state = _read();
    final oldest = _now().toUtc().subtract(maxAge);
    final before = state.entries.length;
    state.entries.removeWhere((e) {
      final at = DateTime.tryParse('${e['event_at']}');
      return at == null || at.isBefore(oldest);
    });
    state.dropped += before - state.entries.length;
    if (state.dropped == 0 && before == state.entries.length) return;
    final last = state.entries.isEmpty ? null : state.entries.last;
    state.entries.add(_entry(
      uid: uid,
      kind: TelemetryKind.error,
      opType: droppedOpType,
      errorCode: 'event',
      message: 'count=${state.dropped}',
      retryCount: 0,
      clientVersion: '${last?['client_version'] ?? 'unknown'}',
      platform: '${last?['platform'] ?? 'unknown'}',
      at: _now().toUtc(),
    ));
    state.dropped = 0;
    _write(state);
  }

  Future<void> _noteRefusal(Object error) async {
    if (++_refusals < refusalsBeforeNotice) return;
    final day = istDateStr(_now());
    if (_noticeDay == day) return;
    _noticeDay = day;
    try {
      final code = error is PostgrestException ? error.code : null;
      await sendRefusalNotice(code ?? 'unknown').timeout(sendTimeout);
    } catch (e, st) {
      onInternalError(e, st);
    }
  }

  void _backOff() {
    _cancelTimers();
    _backoffTimer?.cancel();
    _backoffTimer = Timer(_nextBackoff, () {
      _backoffTimer = null;
      unawaited(flush());
    });
    final doubled = _nextBackoff * 2;
    _nextBackoff = doubled > maxBackoff ? maxBackoff : doubled;
  }

  void _noteUser(String uid) {
    if (_lastUid == uid) return;
    if (_lastUid != null) {
      _backoffTimer?.cancel();
      _backoffTimer = null;
      _nextBackoff = firstBackoff;
      _refusals = 0;
    }
    _lastUid = uid;
  }

  void _arm(TelemetryKind kind, _State state, String uid) {
    if (_backoffTimer != null) return;
    if (state.entries.where((e) => e['uid'] == uid).length >= maxBatch) {
      final since =
          _lastFlushAt == null ? flushFloor : _now().difference(_lastFlushAt!);
      final wait = since >= flushFloor || since.isNegative
          ? Duration.zero
          : flushFloor - since;
      _floorTimer ??= Timer(wait, _onTimer);
      return;
    }
    if (kind == TelemetryKind.error) {
      _errorTimer ??= Timer(errorDelay, _onTimer);
    } else {
      _productTimer ??= Timer(productDelay, _onTimer);
    }
  }

  /// Clears the fired timers first: a flush that returns early (switched off,
  /// paused) would leave them set, and `??=` in [_arm] would never arm again.
  void _onTimer() {
    _cancelTimers();
    unawaited(flush());
  }

  void _cancelTimers() {
    _errorTimer?.cancel();
    _productTimer?.cancel();
    _floorTimer?.cancel();
    _errorTimer = _productTimer = _floorTimer = null;
  }

  void _enforceCaps(_State state) {
    final newest = state.entries.last;
    bool same(Map<String, dynamic> e) =>
        e['uid'] == newest['uid'] && e['op_type'] == newest['op_type'];
    if (state.entries.where(same).length > maxPerOpType) {
      // Keep the first (usually the cause) and the newest; drop the second.
      final first = state.entries.indexWhere(same);
      state.entries.removeAt(state.entries.indexWhere(same, first + 1));
      state.dropped++;
    }
    var bytes = 0;
    if (state.entries.length > maxEntries ||
        (bytes = _bytes(state.entries)) > maxBytes) {
      while (state.entries.length > 1 &&
          (state.entries.length > maxEntries || bytes > maxBytes)) {
        final product =
            state.entries.indexWhere((e) => e['kind'] != TelemetryKind.error.name);
        state.entries.removeAt(product < 0 ? 0 : product);
        state.dropped++;
        bytes = _bytes(state.entries);
      }
    }
  }

  static int _bytes(List<Map<String, dynamic>> entries) =>
      utf8.encode(jsonEncode(entries)).length;

  void _remove(List<Map<String, dynamic>> sent, {int dropped = 0}) {
    final ids = {for (final e in sent) e['id']};
    final state = _read();
    state.entries.removeWhere((e) => ids.contains(e['id']));
    state.dropped += dropped;
    _write(state);
  }

  static Map<String, dynamic> _entry({
    required String uid,
    required TelemetryKind kind,
    required String opType,
    required String errorCode,
    required String? message,
    required int retryCount,
    required String clientVersion,
    required String platform,
    required DateTime at,
  }) =>
      {
        'id': const Uuid().v4(),
        'uid': uid,
        'kind': kind.name,
        'op_type': opType,
        'error_code': errorCode.isEmpty ? 'UnknownError' : errorCode,
        'error_message': message,
        'retry_count': retryCount,
        'client_version': clientVersion,
        'platform': platform,
        'event_at': at.toIso8601String(),
      };

  static Map<String, dynamic> _row(Map<String, dynamic> e) => {
        for (final k in const [
          'id',
          'op_type',
          'error_code',
          'error_message',
          'retry_count',
          'client_version',
          'platform',
          'event_at',
        ])
          k: e[k],
        'user_id': e['uid'],
      };

  /// At most [max] code units, never half a surrogate pair.
  static String _cut(String text, int max) {
    if (text.length <= max) return text;
    final last = text.codeUnitAt(max - 1);
    return text.substring(0, last >= 0xD800 && last <= 0xDBFF ? max - 1 : max);
  }

  _State _read() => _State.from(box().get(storageKey));

  /// Hive shows the new value to the next read before the disk write ends; a
  /// failed write takes it back, which is reported.
  void _write(_State state) {
    unawaited(box().put(storageKey, state.toMap()).catchError(onInternalError));
  }
}

enum TelemetrySendError { badData, userGone, refused, transient }

/// Only a fault in the ROW may cost a row. Everything else keeps the queue.
TelemetrySendError classifySendError(Object error) {
  if (error is! PostgrestException) return TelemetrySendError.transient;
  final code = error.code ?? '';
  if (code.length == 5) {
    if (code.startsWith('22') || code == '23502' || code == '23514') {
      return TelemetrySendError.badData;
    }
    if (code == '23503') return TelemetrySendError.userGone;
    if (RegExp('^(08|53|57)').hasMatch(code)) return TelemetrySendError.transient;
  }
  if (code.isEmpty || RegExp(r'^(5\d\d|408|429)$').hasMatch(code)) {
    return TelemetrySendError.transient;
  }
  return TelemetrySendError.refused;
}

class _State {
  _State(this.entries, this.dropped, this.day, this.used, this.usedHigh);

  factory _State.from(dynamic raw) {
    if (raw is! Map) return _State([], 0, '', 0, 0);
    int count(String key) => raw[key] is int ? raw[key] as int : 0;
    final list = raw['entries'];
    return _State(
      [
        if (list is List)
          for (final e in list)
            if (e is Map) Map<String, dynamic>.from(e),
      ],
      count('dropped'),
      '${raw['day'] ?? ''}',
      count('used'),
      count('used_high'),
    );
  }

  final List<Map<String, dynamic>> entries;
  int dropped;
  String day;
  int used;
  int usedHigh;

  Map<String, dynamic> toMap() => {
        'entries': entries,
        'dropped': dropped,
        'day': day,
        'used': used,
        'used_high': usedHigh,
      };
}
