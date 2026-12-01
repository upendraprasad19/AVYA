// lib/core/services/sync/telemetry_resend_queue.dart
//
// OI-559 — the queue of error reports whose post to `log-client-error` failed,
// and the pass that sends them again. Plan: docs/plans/oi559-error-resend.md.
//
// An entry leaves the queue only when the server INSERTED it, when the cap trims
// it, when app data is wiped, or when it is not a report at all. Nothing is
// dropped for failing.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart' show Box;
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:uuid/uuid.dart';

import 'package:icanbefitter/core/services/error_telemetry.dart';

/// What was true when a failure happened, captured before anything is awaited.
class TelemetryFailureOrigin {
  const TelemetryFailureOrigin({
    required this.uid,
    required this.signedOut,
    required this.queuedAt,
    required this.clientVersion,
    required this.retryCount,
  });

  /// The signed-in user, or the last one this process saw. Null when unknown.
  final String? uid;

  /// True when nobody was signed in at the moment of the failure.
  final bool signedOut;

  /// UTC, ISO-8601. Null when the clock could not be read.
  final String? queuedAt;
  final String? clientVersion;
  final int retryCount;
}

class TelemetryResendQueue {
  TelemetryResendQueue({
    required this.box,
    required this.storageKey,
    required this.maxEntries,
    required this.liveUserId,
    required this.prepare,
    required this.send,
    required this.currentClientVersion,
    required this.platform,
    this.sendLimit = const Duration(seconds: 30),
    this.clock = DateTime.now,
  });

  final Box<dynamic> Function() box;
  final String storageKey;
  final int maxEntries;
  final String? Function() liveUserId;

  /// Runs before each send (a token refresh), bounded by [sendLimit]. A
  /// failure here is not about the entry: the pass stops and keeps it.
  final Future<void> Function() prepare;

  /// Posts one report and returns the response data.
  final Future<Object?> Function(Map<String, dynamic> body) send;
  final String Function() currentClientVersion;
  final String Function() platform;
  final Duration sendLimit;
  final DateTime Function() clock;

  /// Answers that may be about this one entry (a body the server refuses).
  static const Set<int> _entryRefusals = {400, 413, 500};
  static const int _maxRefusalsPerPass = 3;
  static const int _messageCap = 500;
  static const int _maxRetryCount = 1000;
  static const _uuid = Uuid();

  String? _lastKnownUid;
  ValueListenable<String?>? _owner;
  Future<void>? _inFlight;

  /// Remembers the last signed-in user, so a failure raised after sign-out can
  /// still be tied to the account it came from.
  void attach(ValueListenable<String?> owner) {
    if (_owner != null) return;
    _owner = owner;
    _lastKnownUid = owner.value;
    owner.addListener(_rememberOwner);
  }

  void detach() {
    _owner?.removeListener(_rememberOwner);
    _owner = null;
  }

  void _rememberOwner() {
    final uid = _owner?.value;
    if (uid != null) _lastKnownUid = uid;
  }

  /// Never throws.
  TelemetryFailureOrigin captureOrigin({required int retryCount}) {
    String? live;
    var read = false;
    try {
      live = liveUserId();
      read = true;
    } catch (_) {}
    String? queuedAt;
    try {
      queuedAt = clock().toUtc().toIso8601String();
    } catch (_) {}
    String? version;
    try {
      version = currentClientVersion();
    } catch (_) {}
    return TelemetryFailureOrigin(
      uid: live ?? _lastKnownUid,
      signedOut: read && live == null,
      queuedAt: queuedAt,
      clientVersion: version,
      retryCount: retryCount,
    );
  }

  /// Redacts row values, then removes U+0000 and unpaired surrogates, which the
  /// database refuses.
  static String cleanText(String raw) {
    final text = ErrorTelemetry.redactRowValues(raw);
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final unit = text.codeUnitAt(i);
      if (unit == 0 || _isLowSurrogate(unit)) {
        i++;
      } else if (_isHighSurrogate(unit)) {
        final paired =
            i + 1 < text.length && _isLowSurrogate(text.codeUnitAt(i + 1));
        if (paired) out.write(text.substring(i, i + 2));
        i += paired ? 2 : 1;
      } else {
        out.writeCharCode(unit);
        i++;
      }
    }
    return out.toString();
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

  /// At most [max] code units, never cutting a surrogate pair in half.
  static String _cut(String text, int max) {
    if (text.length <= max) return text;
    final end = _isHighSurrogate(text.codeUnitAt(max - 1)) ? max - 1 : max;
    return text.substring(0, end);
  }

  /// Stores a report whose live post failed. Never throws.
  Future<void> enqueue(
      String opType, Object error, TelemetryFailureOrigin origin) async {
    try {
      String text;
      try {
        text = error.toString();
      } catch (_) {
        text = error.runtimeType.toString();
      }
      final entry = <String, dynamic>{
        'id': _uuid.v4(),
        'op_type': opType,
        // `error` is the key the pre-fix drain reads (kill switch).
        'error': _cut(cleanText(text), _messageCap),
        'queued_at': origin.queuedAt,
        'error_code': error.runtimeType.toString(),
        'uid': origin.uid,
        'signed_out': origin.signedOut,
        'client_version': origin.clientVersion,
        'retry_count': origin.retryCount,
      };
      // Index 0 is newest. Read and write with no await between them.
      final queue = _read()..insert(0, entry);
      while (queue.length > maxEntries) {
        queue.removeLast();
      }
      await box().put(storageKey, queue);
    } catch (_) {
      // Last resort: reporting a reporting failure would recurse.
    }
  }

  /// Sends what is queued. One pass at a time; a second caller joins it.
  Future<void> drain() =>
      _inFlight ??= _pass().whenComplete(() => _inFlight = null);

  Future<void> _pass() async {
    try {
      if (liveUserId() == null) return;
      final ids = await _startPass();
      var refusals = 0;
      // Each id once. Entries queued during the pass wait for the next one.
      for (final id in ids) {
        final entry = _find(id);
        if (entry == null) continue;
        var live = liveUserId();
        if (live == null) return;
        if (_belongsToAnother(entry, live)) continue;

        final Map<String, dynamic> body;
        try {
          body = _bodyOf(entry);
        } catch (e, st) {
          debugPrint('[TelemetryResendQueue] entry not sendable: $e');
          // Not queued on failure, so this cannot feed itself.
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'telemetry_resend_entry'));
          await _moveToFront(id);
          if (++refusals >= _maxRefusalsPerPass) return;
          continue;
        }

        try {
          await prepare().timeout(sendLimit);
        } catch (_) {
          return;
        }
        // The account can change, and the box can be wiped, during the await.
        live = liveUserId();
        if (live == null) return;
        if (_find(id) == null || _belongsToAnother(entry, live)) continue;

        try {
          final data = await send(body).timeout(sendLimit);
          if (!_wasInserted(data)) return;
          await _remove(id);
        } on FunctionException catch (e) {
          if (!_entryRefusals.contains(e.status)) return;
          await _moveToFront(id);
          if (++refusals >= _maxRefusalsPerPass) return;
        } catch (_) {
          return;
        }
      }
    } catch (e, st) {
      debugPrint('[TelemetryResendQueue] pass stopped: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'telemetry_resend_pass'));
    }
  }

  /// A rate-limited reply also says `ok: true` and inserts nothing.
  static bool _wasInserted(Object? data) =>
      data is Map && data['ok'] == true && data['rate_limited'] != true;

  static bool _belongsToAnother(Map<dynamic, dynamic> entry, String live) {
    final uid = entry['uid'];
    return uid is String && uid.isNotEmpty && uid != live;
  }

  Map<String, dynamic> _bodyOf(Map<dynamic, dynamic> entry) {
    final code = entry['error_code'];
    final version = entry['client_version'];
    final retries = entry['retry_count'];
    final signedOut = entry['signed_out'] == true ? '; signed out' : '';
    return {
      'error_code': code is String && code.isNotEmpty ? code : 'String',
      'error_message': '${cleanText(entry['error'] as String)} '
          '[re-sent; queued ${_stampOf(entry['queued_at'])}$signedOut]',
      'op_type': entry['op_type'] as String,
      'retry_count':
          retries is int && retries >= 0 && retries <= _maxRetryCount
              ? retries
              : 0,
      'client_version': version is String && version.isNotEmpty
          ? version
          : currentClientVersion(),
      'platform': platform(),
    };
  }

  /// To the second. Entries written before this fix carry no zone.
  static String _stampOf(Object? raw) {
    final parsed = raw is String ? DateTime.tryParse(raw) : null;
    if (parsed == null) return 'time unknown';
    final seconds = parsed.toIso8601String().substring(0, 19);
    return parsed.isUtc ? '${seconds}Z' : '$seconds device time';
  }

  /// A growable copy of what is stored. Anything that is not a list reads as
  /// empty, so the next write replaces it instead of every call failing on it.
  List<dynamic> _read() {
    final raw = box().get(storageKey);
    return raw is List ? List<dynamic>.from(raw) : <dynamic>[];
  }

  /// Removes what can never be sent, gives older entries an id, and returns the
  /// ids oldest first.
  Future<List<String>> _startPass() async {
    final kept = <Map<dynamic, dynamic>>[];
    var removed = 0;
    var changed = false;
    for (final raw in _read()) {
      if (raw is! Map || raw['op_type'] is! String || raw['error'] is! String) {
        removed++;
        changed = true;
      } else if (raw['id'] is! String) {
        kept.add(<dynamic, dynamic>{...raw, 'id': _uuid.v4()});
        changed = true;
      } else {
        kept.add(raw);
      }
    }
    if (removed > 0) {
      debugPrint(
          '[TelemetryResendQueue] removed $removed unreadable entries');
    }
    if (changed) await box().put(storageKey, kept);
    return <String>{for (final e in kept.reversed) e['id'] as String}.toList();
  }

  Map<dynamic, dynamic>? _find(String id) {
    for (final raw in _read()) {
      if (raw is Map && raw['id'] == id) return raw;
    }
    return null;
  }

  int _indexOf(List<dynamic> queue, String id) =>
      queue.indexWhere((e) => e is Map && e['id'] == id);

  /// Removes from a FRESH read: nothing is written back from an older copy.
  Future<void> _remove(String id) async {
    final queue = _read();
    final i = _indexOf(queue, id);
    if (i < 0) return;
    queue.removeAt(i);
    await box().put(storageKey, queue);
  }

  /// Takes a refused entry out of the way of the ones behind it.
  Future<void> _moveToFront(String id) async {
    final queue = _read();
    final i = _indexOf(queue, id);
    if (i < 0) return;
    queue.insert(0, queue.removeAt(i));
    await box().put(storageKey, queue);
  }
}
