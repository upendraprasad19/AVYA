/// The steps of an account's first week (first month 4, plan
/// docs/plans/2026-12-29-first-month-4-first-week.md): each with the IST day it
/// first happened. On the phone first; the cloud copy
/// (`public.user_first_weeks`) follows the account and is what the founder's
/// numbers count.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../../shared/repositories/user_repository.dart';
import '../utils/ist_date.dart';
import 'day_swap/day_swap_rules.dart';
import 'deleted_account_watch.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'rank_rules.dart' show rankStampOf;
import 'supabase_service.dart';
import 'sync_service.dart';

/// The marks the server takes.
abstract final class FirstWeekMark {
  /// Sign-up ended on a build with the first week. Without it there is none.
  static const started = 'started';

  /// "Want to start today?" was answered.
  static const restAsked = 'rest_asked';

  /// "When will you train?" was answered, "Later" included, or can no longer
  /// come.
  static const timeAsked = 'time_asked';

  /// A usual workout time is saved.
  static const timeSet = 'time_set';

  /// The phone lets the app notify.
  static const pushOn = 'push_on';
  static const workout = 'workout';
  static const meal = 'meal';
  static const coach = 'coach';
  static const allDone = 'all_done';
}

const int kFirstWeekDays = 7;

/// Seven days from sign-up on, and only for an account that signed up on a
/// build with the first week.
bool inFirstWeek(Map<String, String> marks, String today) {
  final started = marks[FirstWeekMark.started];
  return started != null &&
      today.compareTo(DaySwapRules.addDays(started, kFirstWeekDays)) < 0;
}

class FirstWeekStore {
  FirstWeekStore._();
  static final FirstWeekStore instance = FirstWeekStore._();

  /// One JSON string in `workoutBox`: it goes with the account's boxes, and the
  /// walks that take every Map of the box do not see it.
  static const String key = 'first_week';
  static const String killSwitch = 'disable_first_week';

  /// How long after its sign-up an account without marks on this phone is asked
  /// about at the server.
  static const Duration askWithin = Duration(days: 10);
  static const Duration retryGap = Duration(seconds: 60);
  static const Duration _sendTimeout = Duration(seconds: 20);

  /// Goes up with every change, a server's reply included.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<void>? _running;
  bool _again = false;
  bool _reported = false;
  bool _serverHasNoFunction = false;
  final Map<String, DateTime> _failedAt = {};

  /// The opening of the account's boxes in which the server was asked.
  int? _askedIn;

  @visibleForTesting
  void debugReset() {
    _running = null;
    _again = _reported = _serverHasNoFunction = false;
    _failedAt.clear();
    _askedIn = null;
    _notifyTaken = false;
  }

  bool _notifyTaken = false;

  /// May the phone ask to notify now? True once in a run of the app: the splash
  /// screen asks, or Home for whoever signed in after it. Not before somebody has
  /// signed up, and not before Home has asked a new account's workout time.
  bool takeNotifyAsk({required bool signedUp}) {
    if (_notifyTaken) return false;
    if (!enabled) return _notifyTaken = true;
    if (HiveUserSession.currentOwnerFullId == null || !signedUp) return false;
    final had = marks;
    // Signed in on another phone in its first week: the server is asked first.
    if (had.isEmpty && _mustAsk) return false;
    return _notifyTaken = !inFirstWeek(had, istTodayStr()) ||
        had.containsKey(FirstWeekMark.timeAsked);
  }

  /// The time question was answered in this run: the phone was asked with it, or
  /// is asked at the next start.
  void leaveNotifyAsk() => _notifyTaken = true;

  /// An account so young that the server may know marks this phone does not.
  bool get _mustAsk =>
      _askedIn != HiveUserSession.sessionOpenGeneration && _signedUpLately();

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  // ── The phone ──────────────────────────────────────────────────

  static final RegExp _day = RegExp(r'^20\d\d-\d\d-\d\d$');
  static Map<String, String> _parse(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.key is String && e.value is String && _day.hasMatch(e.value))
              e.key as String: e.value as String,
      };

  Map<String, dynamic> _read() {
    try {
      final raw = HiveService.instance.workoutBox.get(key);
      final map = raw is String ? jsonDecode(raw) : null;
      if (map is Map<String, dynamic>) return map;
    } catch (_) {/* no session, or not readable: no first week */}
    return {};
  }

  Map<String, String> get marks => _parse(_read()['marks']);

  void _put(Map<String, String> marks, {required bool sent}) {
    // Readable at once: Hive fills the box before it writes the file.
    unawaited(HiveService.instance.workoutBox
        .put(key, jsonEncode({'marks': marks, if (sent) 'sent': true}))
        .catchError((Object e, StackTrace st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'first_week_write'));
    }));
    revision.value++;
  }

  /// Sign-up ended.
  void begin() {
    if (HiveUserSession.currentOwnerFullId == null || !enabled) return;
    if (marks.containsKey(FirstWeekMark.started)) return;
    _put({...marks, FirstWeekMark.started: istTodayStr()}, sent: false);
    unawaited(sync());
  }

  /// [names] happened, if not before. Nothing without a first week.
  void mark(Iterable<String> names) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final had = marks;
    if (!had.containsKey(FirstWeekMark.started)) return;
    final now = {for (final n in names) n: istTodayStr(), ...had};
    if (now.length == had.length) return;
    _put(now, sent: false);
    unawaited(sync());
  }

  // ── The cloud ──────────────────────────────────────────────────

  /// Sends marks the server does not have, and asks for those of a new account
  /// that this phone does not know. Never throws.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  Future<void> _run() async {
    await null; // `_running` is set before the end below can clear it
    try {
      do {
        _again = false;
        String? uid;
        try {
          uid = _liveUid();
          if (uid != null && !_serverHasNoFunction && enabled) {
            await _exchange(uid);
          }
        } on PostgrestException catch (e, st) {
          if (e.code == 'PGRST202' || e.code == '404') {
            // Not on this server yet: quiet for the rest of this run.
            _serverHasNoFunction = true;
          } else {
            _failed(uid, e, st);
          }
        } catch (e, st) {
          _failed(uid, e, st);
        }
      } while (_again);
    } finally {
      _running = null;
    }
  }

  void _failed(String? uid, Object e, StackTrace st) {
    debugPrint('[FirstWeekStore] ${e.runtimeType}');
    if (uid != null) _failedAt[uid] = nowWall();
    if (_reported) return;
    _reported = true;
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'first_week_send'));
  }

  /// Sign-out and account deletion wipe the boxes BEFORE they end the session,
  /// so the session alone does not say whose boxes are open.
  String? _liveUid() {
    if (AuthNotifier.signOutInProgress ||
        DeletedAccountWatch.ownDeletionRunning) {
      return null;
    }
    final uid = SupabaseService.instance.currentUser?.id;
    return uid != null && uid == HiveUserSession.currentOwnerFullId
        ? uid
        : null;
  }

  bool _signedUpLately() {
    final at = rankStampOf(
        UserRepository.instance.getProfile()?['onboarding_completed_at']);
    return at != null && nowWall().difference(at) < askWithin;
  }

  Future<void> _exchange(String uid) async {
    final session = HiveUserSession.sessionOpenGeneration;
    final mine = marks;
    if (mine.isEmpty
        ? !_mustAsk
        : _read()['sent'] == true) {
      return;
    }
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) return;
    final bearer =
        await SyncService.instance.ownerBearerFor(uid).timeout(_sendTimeout);
    if (bearer == null) return;
    final reply = await SupabaseService.instance.client
        .rpc('record_first_week', params: {'p_marks': mine})
        .setHeader('Authorization', bearer)
        .timeout(_sendTimeout);
    if (reply is! Map) throw StateError('record_first_week: no marks');
    // The boxes may be another account's by now.
    if (_liveUid() != uid || HiveUserSession.sessionOpenGeneration != session) {
      return;
    }
    _askedIn = session;
    final theirs = _parse(reply);
    // The server returns the earlier day of each mark it was sent.
    final now = {...marks, ...theirs};
    if (now.isEmpty) {
      revision.value++; // the answer is known now
      return;
    }
    // A mark made during the send asked for a round of its own.
    _put(now, sent: now.length == theirs.length);
  }
}
