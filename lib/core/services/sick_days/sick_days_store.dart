/// The sick days of this account (first month 3b, plan
/// docs/plans/2026-12-29-first-month-3b-sick-days.md): which dates, protected or
/// not, and each day's own schedule row as it was. The rows of the schedule
/// follow it (`SickDaysService`). Hive first; one row per user in the cloud
/// (`public.user_sick_days`); two phones merge day by day, the later word wins.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../../utils/day_key.dart';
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
  const SickDay({
    required this.isProtected,
    this.ended = false,
    this.original,
    this.changedAt = 0,
    this.rowAt = 0,
  });

  /// When (ms) sick or ended was last said, and when [original] was last kept:
  /// two phones merge a day by the later of each ([SickDaysStore] sets them).
  final int changedAt, rowAt;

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
      changedAt: _ms(raw['c']),
      rowAt: _ms(raw['r']),
    );
  }

  Map<String, dynamic> toMap() => {
    'p': isProtected,
    if (ended) 'e': true,
    'o': ?original,
    if (changedAt > 0) 'c': changedAt,
    if (rowAt > 0) 'r': rowAt,
  };

  SickDay withOriginal(Map<String, dynamic>? row) => _with(original: row);
  SickDay asEnded() => _with(ended: true, original: original);

  SickDay _with({
    required Map<String, dynamic>? original,
    bool? ended,
    int? changedAt,
    int? rowAt,
  }) => SickDay(
    isProtected: isProtected,
    ended: ended ?? this.ended,
    original: original,
    changedAt: changedAt ?? this.changedAt,
    rowAt: rowAt ?? this.rowAt,
  );

  /// This day as a change made at [now] to [before].
  SickDay _stamped(SickDay? before, int now) => _with(
    original: original,
    changedAt:
        before == null ||
            before.isProtected != isProtected ||
            before.ended != ended
        ? now
        : before.changedAt,
    rowAt: _same(before?.original, original) ? before?.rowAt ?? 0 : now,
  );

  /// The later word on the day, with the later copy of its workout.
  SickDay _mergedWith(SickDay other) {
    final said = other.changedAt > changedAt ? other : this;
    final row = other.original != null && (original == null || other.rowAt > rowAt)
        ? other
        : this;
    return said._with(original: row.original, rowAt: row.rowAt);
  }
}

int _ms(Object? v) => v is num ? v.toInt() : 0;

/// Equal as JSON, whatever the order of the keys: Postgres stores them in its own.
bool _same(Object? a, Object? b) => switch ((a, b)) {
  (final Map x, final Map y) =>
    x.length == y.length &&
        x.entries.every((e) => y.containsKey(e.key) && _same(e.value, y[e.key])),
  (final List x, final List y) =>
    x.length == y.length &&
        [for (var i = 0; i < x.length; i++) _same(x[i], y[i])].every((v) => v),
  _ => a == b,
};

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

  /// The opening of the account's boxes in which the server was asked, and when.
  int? _askedIn;
  DateTime? _askedAt;

  /// Another phone may have changed the days while this one stayed open.
  static const Duration askAgain = Duration(hours: 1);

  @visibleForTesting
  void debugReset() {
    _running = null;
    _reported = false;
    _serverHasNoFunction = false;
    _failedAt.clear();
    _askedIn = null;
    _askedAt = null;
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
        if (e.key is String && parseDayKey(e.key as String) != null)
          e.key as String: ?SickDay.parse(e.value),
  };

  /// Every day known, ended ones included.
  Map<String, SickDay> all() => _parseDays(_read()['days']);

  /// The sick day that stands on [date], or null.
  SickDay? on(String date) {
    final day = all()[date];
    return day == null || day.ended ? null : day;
  }

  /// The days without a gym (first month 3c), beside the dates in the same
  /// value. What stands beside them is `{c: when it was said, v: the value}`:
  /// the later word wins, "none" included.
  NoGym? get noGym => NoGym.parse(_other(_noGymKey));
  Object? _other(String key) {
    final said = _others(_read()['days'])[key];
    return said is Map ? said['v'] : null;
  }

  static const String _noGymKey = 'gym';

  /// The injuries said on Home (first month 3d), each with the day it was last
  /// spoken of. Those of Edit Profile are not here.
  Map<String, String> get sore {
    final raw = _other(_soreKey);
    return {
      if (raw is Map)
        for (final e in raw.entries)
          if ((e.key, e.value) case (final String part, final String day)
              when parseDayKey(day) != null)
            part: day,
    };
  }

  static const String _soreKey = 'sore';

  /// What [days] holds beside the dates.
  static Map<String, dynamic> _others(Object? days) => {
    if (days is Map)
      for (final e in days.entries)
        if (e.key is String && parseDayKey(e.key as String) == null)
          e.key as String: e.value,
  };

  /// Writes [days] as this phone's newest change and sends it.
  void change(Map<String, SickDay> days) {
    final before = all();
    _change(
      (now) => {for (final e in days.entries) e.key: e.value._stamped(before[e.key], now)},
      (now) => _others(_read()['days']),
    );
  }

  /// As [change], for the days without a gym; null ends them.
  void changeNoGym(NoGym? period) => _with(_noGymKey, period?.toMap());

  void changeSore(Map<String, String> parts) => _with(_soreKey, parts);

  void _with(String key, Object? value) => _change(
    (now) => all(),
    (now) => {
      ..._others(_read()['days']),
      key: {'c': now, 'v': ?value},
    },
  );

  void _change(
    Map<String, SickDay> Function(int now) days,
    Map<String, dynamic> Function(int now) others,
  ) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final before = _read()['at'];
    final now = nowWall().millisecondsSinceEpoch;
    // Later than what is stored, whatever the clock did.
    final at = before is int && before >= now ? before + 1 : now;
    _put(_tidy(days(at), others(at)), at: at, sent: false);
    unawaited(sync());
  }

  /// The value as it is stored and sent.
  static Map<String, dynamic> _tidy(
    Map<String, SickDay> days,
    Map<String, dynamic> others,
  ) {
    final today = istTodayStr();
    final oldest = DaySwapRules.addDays(today, -keepDays);
    // The workout of a past sick day stays: an extra week and a repeated phase
    // copy the days as they were planned. That of an ended one is back.
    SickDay slim(String date, SickDay day) =>
        day.ended && date.compareTo(today) < 0
        ? day._with(original: null, rowAt: 0)
        : day;
    return {
      for (final date in days.keys.toList()..sort())
        if (date.compareTo(oldest) >= 0) date: slim(date, days[date]!).toMap(),
      ...others,
    };
  }

  void _put(Map<String, dynamic> kept, {required int at, required bool sent}) {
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
    final before = _read();
    final unsent = before['at'] is int && before['sent'] != true;
    final asked = _askedAt;
    if (!unsent &&
        _askedIn == session &&
        asked != null &&
        nowWall().difference(asked).abs() < askAgain) {
      return false;
    }
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) {
      return false;
    }
    final bearer = await SyncService.instance
        .ownerBearerFor(uid)
        .timeout(_sendTimeout);
    if (bearer == null) return false;
    // The boxes may be another account's after each wait.
    bool gone() =>
        _liveUid() != uid || HiveUserSession.sessionOpenGeneration != session;

    // What another phone said comes first: sending without looking would undo
    // it ("I'm better" there, a plan built again here).
    final theirs = await _call(bearer, null, null);
    if (gone()) return false;
    _askedIn = session;
    _askedAt = nowWall();
    final mine = _read();
    final myAt = _ms(mine['at']);
    final theirAt = _ms(theirs?['at']);
    if (theirs == null && myAt == 0) return false; // nothing here or there
    final theirDays = theirs?['days'];
    final merged = _merge(mine['days'], theirDays);
    final took = !_same(merged, mine['days'] ?? const {});
    if (theirDays is Map &&
        merged.entries.every((e) => _same(e.value, theirDays[e.key]))) {
      if (took || mine['sent'] != true) _put(merged, at: theirAt, sent: true);
      return took;
    }
    final at = myAt > theirAt ? myAt : theirAt + 1;
    if (took || at != myAt) _put(merged, at: at, sent: false);
    final reply = await _call(bearer, merged, at);
    if (gone()) return took;
    // Not kept: another phone was quicker. Not the same: changed during the
    // send. Both go at the next call.
    if (reply?['kept'] == true && _read()['at'] == at) {
      // At a time the server's own clock allows.
      _put(merged, at: _ms(reply!['at']), sent: true);
    }
    return took;
  }

  Future<Map<String, dynamic>?> _call(
    String bearer,
    Map<String, dynamic>? days,
    int? at,
  ) async {
    final reply = await SupabaseService.instance.client
        .rpc('record_sick_days', params: {'p_days': days, 'p_at': at})
        .setHeader('Authorization', bearer)
        .timeout(_sendTimeout);
    if (reply == null) return null;
    if (reply is! Map || reply['at'] is! num) {
      throw StateError('record_sick_days: no row');
    }
    return Map<String, dynamic>.from(reply);
  }

  /// The later word on each day and on what stands beside them.
  static Map<String, dynamic> _merge(Object? mine, Object? theirs) {
    final days = _parseDays(mine);
    for (final e in _parseDays(theirs).entries) {
      days[e.key] = days[e.key]?._mergedWith(e.value) ?? e.value;
    }
    final others = _others(mine);
    for (final e in _others(theirs).entries) {
      final had = others[e.key], said = e.value;
      if (had is! Map || said is Map && _ms(said['c']) > _ms(had['c'])) {
        others[e.key] = said;
      }
    }
    return _tidy(days, others);
  }
}
