/// The sick days of this account (first month 3b, plan
/// docs/plans/2026-12-29-first-month-3b-sick-days.md): which dates, protected or
/// not, and each day's own schedule row as it was. The rows of the schedule
/// follow it (`SickDaysService`). Hive first; one row per user in the cloud
/// (`public.user_sick_days`), the newest change wins.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../../utils/ist_date.dart';
import '../day_swap/day_swap_rules.dart';
import '../deleted_account_watch.dart';
import '../error_telemetry.dart';
import '../hive_service.dart';
import '../hive_user_session.dart';
import '../no_gym/no_gym_rules.dart';
import '../supabase_service.dart';
import '../sync_service.dart';

@immutable
class SickDay {
  const SickDay({required this.isProtected, this.ended = false, this.original});

  /// Keeps the streak, as a rest day does.
  final bool isProtected;

  /// "I'm better" came before or on this day. It counts for nothing; [original]
  /// stays until the row is back.
  final bool ended;

  /// The day's schedule row before it became a rest day.
  final Map<String, dynamic>? original;

  static SickDay? parse(Object? raw) {
    if (raw is! Map) return null;
    final o = raw['o'];
    return SickDay(
      isProtected: raw['p'] == true,
      ended: raw['e'] == true,
      original: o is Map ? Map<String, dynamic>.from(o) : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'p': isProtected,
    if (ended) 'e': true,
    'o': ?original,
  };

  SickDay withOriginal(Map<String, dynamic>? row) =>
      SickDay(isProtected: isProtected, ended: ended, original: row);
  SickDay asEnded() =>
      SickDay(isProtected: isProtected, ended: true, original: original);
}

class SickDaysStore {
  SickDaysStore._();
  static final SickDaysStore instance = SickDaysStore._();

  /// One JSON string in `workoutBox`: it goes with the account's boxes, and the
  /// walks that take every Map of the box do not see it.
  static const String key = 'sick_days';
  static const String killSwitch = 'disable_sick_days';

  /// The 90 days of the budget, and some room.
  static const int keepDays = 100;
  static const Duration retryGap = Duration(seconds: 60);
  static const Duration _sendTimeout = Duration(seconds: 20);

  /// Goes up with every change, one taken from the server included.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<bool>? _running;
  bool _reported = false;
  bool _serverHasNoFunction = false;
  final Map<String, DateTime> _failedAt = {};

  /// The opening of the account's boxes in which the server was asked.
  int? _askedIn;

  @visibleForTesting
  void debugReset() {
    _running = null;
    _reported = false;
    _serverHasNoFunction = false;
    _failedAt.clear();
    _askedIn = null;
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  Map<String, dynamic> _read() {
    try {
      final raw = HiveService.instance.workoutBox.get(key);
      final map = raw is String ? jsonDecode(raw) : null;
      if (map is Map<String, dynamic>) return map;
    } catch (_) {
      /* no session, or not readable: no sick days */
    }
    return {};
  }

  static Map<String, SickDay> _parseDays(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.key is String && DateTime.tryParse(e.key as String) != null)
          e.key as String: ?SickDay.parse(e.value),
  };

  /// Every day known, ended ones included.
  Map<String, SickDay> all() => _parseDays(_read()['days']);

  /// The sick day that stands on [date], or null.
  SickDay? on(String date) {
    final day = all()[date];
    return day == null || day.ended ? null : day;
  }

  /// The days without a gym (first month 3c). Beside the dates in the same
  /// value, so the newest change wins for both.
  NoGym? get noGym => NoGym.parse(_others(_read()['days'])[_noGymKey]);
  static const String _noGymKey = 'gym';

  /// The injuries said on Home (first month 3d), each with the day it was last
  /// spoken of. Those of Edit Profile are not here.
  Map<String, String> get sore {
    final raw = _others(_read()['days'])[_soreKey];
    return {
      if (raw is Map)
        for (final e in raw.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
    };
  }

  static const String _soreKey = 'sore';

  /// What [days] holds beside the dates.
  static Map<String, dynamic> _others(Object? days) => {
    if (days is Map)
      for (final e in days.entries)
        if (e.key is String && DateTime.tryParse(e.key as String) == null)
          e.key as String: e.value,
  };

  /// Writes [days] as this phone's newest change and sends it.
  void change(Map<String, SickDay> days) =>
      _change(days, _others(_read()['days']));

  /// As [change], for the days without a gym; null ends them.
  void changeNoGym(NoGym? period) => _with(_noGymKey, period?.toMap());

  void changeSore(Map<String, String> parts) =>
      _with(_soreKey, parts.isEmpty ? null : parts);

  void _with(String key, Object? value) => _change(all(), {
    ..._others(_read()['days'])..remove(key),
    key: ?value,
  });

  void _change(Map<String, SickDay> days, Map<String, dynamic> others) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final before = _read()['at'];
    final now = nowWall().millisecondsSinceEpoch;
    // Later than what is stored, whatever the clock did.
    final at = before is int && before >= now ? before + 1 : now;
    _put(days, others, at: at, sent: false);
    unawaited(sync());
  }

  void _put(
    Map<String, SickDay> days,
    Map<String, dynamic> others, {
    required int at,
    required bool sent,
  }) {
    final today = istTodayStr();
    final oldest = DaySwapRules.addDays(today, -keepDays);
    final kept = {
      for (final date in days.keys.toList()..sort())
        if (date.compareTo(oldest) >= 0)
          // The workout of a past day stays too: an extra week and a repeated
          // phase copy the days as they were planned.
          date: days[date]!.toMap(),
      ...others,
    };
    // Readable at once: Hive fills the box before it writes the file.
    unawaited(
      HiveService.instance.workoutBox
          .put(
            key,
            jsonEncode({'at': at, if (sent) 'sent': true, 'days': kept}),
          )
          .catchError((Object e, StackTrace st) {
            unawaited(
              ErrorTelemetry.recordNonFatal(e, st, reason: 'sick_days_write'),
            );
          }),
    );
    revision.value++;
  }

  // ── The cloud ──────────────────────────────────────────────────

  /// Sends a change the server does not have, and asks once per opening of the
  /// boxes what it has. True when the server's days were taken over. Never
  /// throws.
  Future<bool> sync() async {
    final before = _running;
    if (before != null) {
      await before;
      // What changed meanwhile, unless somebody else is sending it.
      if (_running != null) return _running!;
    }
    final run = _running = _once();
    try {
      return await run;
    } finally {
      if (identical(_running, run)) _running = null;
    }
  }

  Future<bool> _once() async {
    String? uid;
    try {
      uid = _liveUid();
      if (uid == null || _serverHasNoFunction || !enabled) return false;
      return await _exchange(uid);
    } on PostgrestException catch (e, st) {
      if (e.code == 'PGRST202' || e.code == '404') {
        // Not on this server yet: quiet for the rest of this run.
        _serverHasNoFunction = true;
        return false;
      }
      _failed(uid, e, st);
    } catch (e, st) {
      _failed(uid, e, st);
    }
    return false;
  }

  void _failed(String? uid, Object e, StackTrace st) {
    debugPrint('[SickDaysStore] ${e.runtimeType}');
    if (uid != null) _failedAt[uid] = nowWall();
    if (_reported) return;
    _reported = true;
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'sick_days_send'));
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

  Future<bool> _exchange(String uid) async {
    final session = HiveUserSession.sessionOpenGeneration;
    final mine = _read();
    final unsent = mine['at'] is int && mine['sent'] != true;
    if (!unsent && _askedIn == session) return false;
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) {
      return false;
    }
    final bearer = await SyncService.instance
        .ownerBearerFor(uid)
        .timeout(_sendTimeout);
    if (bearer == null) return false;
    final reply = await SupabaseService.instance.client
        .rpc(
          'record_sick_days',
          params: {
            'p_days': unsent ? mine['days'] : null,
            'p_at': unsent ? mine['at'] : null,
          },
        )
        .setHeader('Authorization', bearer)
        .timeout(_sendTimeout);
    // The boxes may be another account's by now.
    if (_liveUid() != uid || HiveUserSession.sessionOpenGeneration != session) {
      return false;
    }
    _askedIn = session;
    if (reply == null) return false; // nothing stored, nothing to store
    if (reply is! Map || reply['at'] is! num) {
      throw StateError('record_sick_days: no row');
    }
    final at = (reply['at'] as num).toInt();
    final now = _read();
    if (now['at'] != mine['at']) return false; // changed during the send
    if (reply['kept'] == true) {
      // The server took this phone's days, at a time its own clock allows.
      _put(_parseDays(now['days']), _others(now['days']), at: at, sent: true);
      return false;
    }
    if (now['at'] == at) return false; // both hold the same
    final own = _parseDays(now['days']);
    _put(
      {
        // A day this phone knows and the newer change does not: ended, so that
        // its workout comes back.
        for (final e in own.entries) e.key: e.value.asEnded(),
        for (final e in _parseDays(reply['days']).entries)
          e.key: e.value.withOriginal(
            e.value.original ?? own[e.key]?.original,
          ),
      },
      _others(reply['days']),
      at: at,
      sent: true,
    );
    return true;
  }
}
