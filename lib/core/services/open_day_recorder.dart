/// Records each IST day on which the signed-in user had AVYA on screen
/// (`public.record_open_day`, which also moves `users.last_active_at`;
/// diagnose 7d1a04, plan docs/plans/user-open-days.md). Only the screen counts:
/// never call this from a timer, a sync, a push handler or anything that runs
/// without somebody looking.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../constants/app_constants.dart';
import '../utils/ist_date.dart';
import '../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import 'app_on_screen.dart';
import 'deleted_account_watch.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'supabase_service.dart';
import 'sync_flags.dart';
import 'sync_service.dart';

/// `syncBox` key prefix of an account's record on this device. The box is
/// shared by accounts, hence the user id; sign-out clears it.
const String kOpenDaysKeyPrefix = 'open_days_';

/// How far back the server takes a day (today and this many before it).
const int kOpenDayBackDays = 7;

class OpenDayRecorder {
  OpenDayRecorder._();
  static final OpenDayRecorder instance = OpenDayRecorder._();

  /// After a failed send, that account is not tried again for this long.
  static const Duration retryGap = Duration(seconds: 60);

  /// A date the server refused (a phone clock running ahead) is tried again
  /// after this long: it may have become true since.
  static const Duration refusedFor = Duration(hours: 1);

  /// A request nobody answers must not hold every later open behind it.
  static const Duration _sendTimeout = Duration(seconds: 20);

  @visibleForTesting
  Duration? debugSendTimeout;

  Duration get _timeout => debugSendTimeout ?? _sendTimeout;

  Future<void>? _running;
  bool _again = false;
  final Map<String, DateTime> _failedAt = {};
  final Map<String, DateTime> _refused = {};
  bool _serverHasNoFunction = false;
  bool _reported = false;

  @visibleForTesting
  bool Function()? debugOnScreen;

  @visibleForTesting
  void debugReset() {
    _running = null;
    _again = false;
    _failedAt.clear();
    _refused.clear();
    _serverHasNoFunction = false;
    _reported = false;
    debugOnScreen = null;
    debugSendTimeout = null;
  }

  /// Somebody may be looking. Never throws and nobody waits for it in the app
  /// (the future is for tests). A call during a run makes it go round again, so
  /// an account change or a new day is not lost.
  Future<void> seen() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    do {
      _again = false;
      try {
        await _once();
      } catch (e, st) {
        debugPrint('[OpenDayRecorder] $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'open_day'));
      }
    } while (_again);
  }

  bool get _enabled => SyncFlags.openDayRecordEnabled;

  /// The account this may write for now, or null. Sign-out and account deletion
  /// wipe the shared box BEFORE they end the session, so the session alone does
  /// not say.
  String? _liveUid() {
    if (AuthNotifier.signOutInProgress ||
        DeletedAccountWatch.ownDeletionRunning) {
      return null;
    }
    return SupabaseService.instance.currentUser?.id;
  }

  Future<void> _once() async {
    if (!_enabled) return;
    final uid = _liveUid();
    if (uid == null) return;
    if (!(debugOnScreen ?? appIsOnScreen)()) return;

    // One read of the clock: the day and its instant cannot disagree.
    final now = nowWall();
    final today = istDateStr(now);
    final record = _read(uid);
    if (record.sent != today &&
        !record.pending.containsKey(today) &&
        !_refusedLately(uid, today, now)) {
      record.pending[today] = {
        'at': now.toUtc().toIso8601String(),
        'platform': kIsWeb
            ? 'web'
            : defaultTargetPlatform == TargetPlatform.iOS
                ? 'ios'
                : 'android',
        'app_version': AppConstants.appVersion,
      };
      await _write(uid, record);
    }
    await _send(uid, now, record);
  }

  Future<void> _send(String uid, DateTime now, _Record record) async {
    if (_serverHasNoFunction || record.pending.isEmpty) return;
    final failed = _failedAt[uid];
    if (failed != null && now.difference(failed).abs() < retryGap) return;

    // Days the server would refuse as too old.
    final oldest = istDateStr(now.subtract(const Duration(days: kOpenDayBackDays)));
    final days = record.pending.keys.toList()..sort();
    for (final day in days) {
      if (day.compareTo(oldest) < 0) {
        record.pending.remove(day);
        await _write(uid, record);
        continue;
      }
      final entry = record.pending[day]!;
      try {
        // Bound to this account: null once the session is somebody else's, and
        // the header keeps a later switch from moving the day to them.
        final bearer =
            await SyncService.instance.ownerBearerFor(uid).timeout(_timeout);
        if (bearer == null) return;
        final reply = await SupabaseService.instance.client
            .rpc('record_open_day', params: {
          'p_opened_on': day,
          'p_opened_at': entry['at'],
          'p_platform': entry['platform'],
          'p_app_version': entry['app_version'],
        }).setHeader('Authorization', bearer).timeout(_timeout);
        if (reply != true) throw StateError('record_open_day said $reply');
        record.pending.remove(day);
        record.sent = day;
        await _write(uid, record);
      } on PostgrestException catch (e, st) {
        if (e.code == '22023') {
          // A date the server will never take (a wrong phone clock).
          _refused['$uid $day'] = now;
          record.pending.remove(day);
          await _write(uid, record);
          continue;
        }
        if (e.code == 'PGRST202' || e.code == '404') {
          // Not on this server yet: quiet for the rest of this run.
          _serverHasNoFunction = true;
          return;
        }
        _failedAt[uid] = now;
        debugPrint('[OpenDayRecorder] send failed: ${e.code}');
        _reportOnce(e, st);
        return;
      } catch (e, st) {
        _failedAt[uid] = now;
        debugPrint('[OpenDayRecorder] send failed: $e');
        if (!_reported) {
          _reported = true;
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'open_day_send'));
        }
        return;
      }
    }
  }

  bool _refusedLately(String uid, String day, DateTime now) {
    final at = _refused['$uid $day'];
    return at != null && now.difference(at).abs() < refusedFor;
  }

  /// One report per run of the app: a phone with no signal fails often.
  void _reportOnce(Object e, StackTrace st) {
    if (_reported) return;
    _reported = true;
    unawaited(
        ErrorTelemetry.recordNonFatal(e, st, reason: 'open_day_send'));
  }

  _Record _read(String uid) {
    final raw = HiveService.instance.syncBox.get('$kOpenDaysKeyPrefix$uid');
    final record = _Record();
    if (raw is! Map) return record;
    if (raw['sent'] is String) record.sent = raw['sent'] as String;
    final pending = raw['pending'];
    if (pending is Map) {
      for (final e in pending.entries) {
        if (e.value is Map) {
          record.pending['${e.key}'] = Map<String, dynamic>.from(e.value as Map);
        }
      }
    }
    return record;
  }

  /// Re-checked before every write: a reply that lands during or after a
  /// sign-out must not put the erased record back.
  Future<void> _write(String uid, _Record record) async {
    if (_liveUid() != uid) return;
    await HiveService.instance.syncBox.put('$kOpenDaysKeyPrefix$uid',
        {'sent': record.sent, 'pending': record.pending});
  }
}

class _Record {
  String? sent;
  final Map<String, Map<String, dynamic>> pending = {};
}

/// The cold start: Supabase is not up at the first frame and a cold start gets
/// no resume event, so the saved session's own event is the signal. Attached by
/// `SupabaseService` once it is up.
StreamSubscription<AuthState> attachOpenDayRecorder(Stream<AuthState> states) {
  watchAppShown(() => unawaited(OpenDayRecorder.instance.seen()));
  return states.listen((state) {
    if (state.event == AuthChangeEvent.initialSession ||
        state.event == AuthChangeEvent.signedIn) {
      unawaited(OpenDayRecorder.instance.seen());
    }
  }, onError: (Object _) {});
}
