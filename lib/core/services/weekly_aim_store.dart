/// The aims somebody took in the Sunday recap (first month 5, plan
/// docs/plans/2026-12-29-first-month-5-sunday-recap.md), one per week. On the
/// phone first; the cloud copy is `public.user_weekly_aims`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'owner_exchange.dart';

/// The names are what the server stores.
enum AimKind {
  /// Protein on [WeeklyAim.goal] days.
  protein,

  /// The next workout after a week with one.
  workout,

  /// One workout after a week without.
  restart,
}

@immutable
class WeeklyAim {
  const WeeklyAim(
      {required this.kind, required this.goal, this.day, this.workout});

  final AimKind kind;
  final int goal;

  /// The workout that was meant, and its day when the aim was taken.
  final String? day;
  final String? workout;

  static WeeklyAim? of(Object? raw) {
    if (raw is! Map) return null;
    final kind = AimKind.values.asNameMap()[raw['k']];
    final goal = raw['g'];
    if (kind == null || goal is! num || goal < 1 || goal > 7) return null;
    final day = raw['d'], workout = raw['n'];
    return WeeklyAim(
      kind: kind,
      goal: goal.toInt(),
      day: day is String ? day : null,
      workout: workout is String && workout.trim().isNotEmpty ? workout : null,
    );
  }

  Map<String, Object> toJson() => {
        'k': kind.name,
        'g': goal,
        'd': ?day,
        'n': ?workout,
      };
}

class WeeklyAimStore extends OwnerExchange {
  WeeklyAimStore._();
  static final WeeklyAimStore instance = WeeklyAimStore._();

  /// One JSON string in `workoutBox`, as `first_week`.
  static const String key = 'weekly_aims';

  /// Turns the recap and its aim off.
  static const String killSwitch = 'disable_week_recap';

  /// The longest workout name the server takes.
  static const int nameLength = 80;

  /// Goes up with every change, a server's reply included.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// The opening of the account's boxes in which the server was asked.
  int? _askedIn;

  /// Asked for by [lookAgain], also while an exchange is under way.
  bool _look = false;

  @override
  void debugReset() {
    super.debugReset();
    _askedIn = null;
    _look = false;
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  static final RegExp _day = RegExp(r'^20\d\d-\d\d-\d\d$');
  static Map<String, WeeklyAim> _parse(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.key is String && _day.hasMatch(e.key as String))
              e.key as String: ?WeeklyAim.of(e.value),
      };

  Map<String, dynamic> _read() {
    try {
      final raw = HiveService.instance.workoutBox.get(key);
      final map = raw is String ? jsonDecode(raw) : null;
      if (map is Map<String, dynamic>) return map;
    } catch (_) {/* no session, or not readable: no aim */}
    return {};
  }

  /// By the Monday the week starts on.
  Map<String, WeeklyAim> get aims => _parse(_read()['aims']);

  void _put(Map<String, WeeklyAim> aims, {required bool sent}) {
    // Readable at once: Hive fills the box before it writes the file.
    unawaited(HiveService.instance.workoutBox
        .put(
            key,
            jsonEncode({
              'aims': {for (final e in aims.entries) e.key: e.value.toJson()},
              if (sent) 'sent': true,
            }))
        .catchError((Object e, StackTrace st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'weekly_aim_write'));
    }));
    revision.value++;
  }

  /// A workout's name as an aim holds it.
  static String shortName(String name) =>
      String.fromCharCodes(name.runes.take(nameLength));

  /// [aim] for the week from [monday] on. An aim that was taken stands.
  void take(String monday, WeeklyAim aim) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final had = aims;
    if (had.containsKey(monday)) return;
    final name = aim.workout;
    _put({
      ...had,
      monday: WeeklyAim(
          kind: aim.kind,
          goal: aim.goal,
          day: aim.day,
          // With a longer one the server leaves the aim out.
          workout: name == null ? null : shortName(name)),
    }, sent: false);
    unawaited(sync());
  }

  /// The recap is open: another phone may have taken an aim since this one asked.
  Future<void> lookAgain() {
    _look = true;
    return sync();
  }

  @override
  String get reason => 'weekly_aim_send';

  @override
  bool get exchangeOn => enabled;

  /// Sends an aim the server does not have; else asks once per opening of the
  /// boxes, for an aim of another phone or from before a new installation.
  @override
  Future<void> exchange(String uid) async {
    final session = HiveUserSession.sessionOpenGeneration;
    final stored = _read();
    if (!_look &&
        _askedIn == session &&
        (stored.isEmpty || stored['sent'] == true)) {
      return;
    }
    _look = false;
    final reply = await call(uid, 'record_weekly_aims', {
      'p_aims': {for (final e in aims.entries) e.key: e.value.toJson()}
    });
    if (reply == null) return;
    _askedIn = session;
    final theirs = _parse(reply);
    // The server's aim of a week stands. One taken during the send asked for a
    // round of its own.
    final mine = aims;
    final before = _parse(stored['aims']);
    final open = {
      for (final e in mine.entries)
        if (!before.containsKey(e.key) && !theirs.containsKey(e.key))
          e.key: e.value,
    };
    if (theirs.isEmpty && open.isEmpty && mine.isEmpty) return;
    _put({...open, ...theirs}, sent: open.isEmpty);
  }
}
