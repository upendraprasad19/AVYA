import 'package:flutter/foundation.dart' show visibleForTesting;

import '../utils/day_key.dart';
import '../utils/ist_date.dart';
import 'health_write_service.dart';
import 'hive_user_session.dart';

/// One sleep as Health Connect tells it.
typedef SleepSession = ({DateTime from, DateTime to});

/// The sleep sessions between two instants, or null when there is no answer.
typedef SleepReader = Future<List<SleepSession>?> Function(
    DateTime from, DateTime to);

/// PURE (OI-695): the hours slept in the night of the day that ends at
/// [dayEnd] (18:00). Overlapping sessions count once (two apps can tell of one
/// night), and a sleep belongs WHOLE to the day its middle falls in, so
/// tonight's early sleep is not added to this morning's. Null when none does.
double? sleptHoursOfNight(Iterable<SleepSession> sessions, DateTime dayEnd) {
  final sorted = [
    for (final s in sessions)
      if (s.to.isAfter(s.from)) s,
  ]..sort((a, b) => a.from.compareTo(b.from));
  final merged = <SleepSession>[];
  for (final s in sorted) {
    if (merged.isEmpty || s.from.isAfter(merged.last.to)) {
      merged.add(s);
    } else if (s.to.isAfter(merged.last.to)) {
      merged.last = (from: merged.last.from, to: s.to);
    }
  }
  final dayStart = _sixPm(dayEnd, daysBack: 1);
  var slept = Duration.zero;
  for (final s in merged) {
    final length = s.to.difference(s.from);
    final middle = s.from.add(length ~/ 2);
    if (middle.isAfter(dayStart) && !middle.isAfter(dayEnd)) slept += length;
  }
  return slept == Duration.zero ? null : slept.inMinutes / 60;
}

/// Test seam (code review of PR 594): the phone's offset from UTC, so the
/// abroad rule runs on a machine in any zone. Null in the app: the phone's own.
@visibleForTesting
Duration? debugPhoneUtcOffset;

/// [t] on the phone's clock: its fields are the phone's wall time.
DateTime _phoneWall(DateTime t) {
  final offset = debugPhoneUtcOffset;
  return offset == null ? t.toLocal() : t.toUtc().add(offset);
}

/// 18:00 on the phone's clock, [daysBack] calendar days before that of [t].
DateTime _sixPm(DateTime t, {int daysBack = 0}) {
  final local = _phoneWall(t);
  final offset = debugPhoneUtcOffset;
  if (offset == null) {
    return DateTime(local.year, local.month, local.day - daysBack, 18);
  }
  return DateTime.utc(local.year, local.month, local.day - daysBack, 18)
      .subtract(offset);
}

/// OI-695 (diagnose 7b3e90): stores last night's hours, and raises yesterday's
/// when it was synced before the night was over. What may be replaced is decided
/// by [HealthWriteService.keepFullerSleep]. True when today's night was stored.
///
/// A missing yesterday stays missing: the health sync runs before the cloud
/// restore, and a new row would keep out a night the user entered by hand.
Future<bool> syncSleepNights(SleepReader read) async {
  // Null at the splash, which syncs before the user's boxes are open.
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return false;
  // ONE instant for the read, the night and the row's name (OI-595).
  final wall = nowWall();
  final sessions = await read(
      _sixPm(wall, daysBack: 2).subtract(const Duration(hours: 12)), wall);
  if (sessions == null || sessions.isEmpty) return false;

  Future<bool> keep(String dayKey, DateTime dayEnd,
      {required bool onlyRaise}) async {
    final hours = sleptHoursOfNight(sessions, dayEnd);
    if (hours == null) return false;
    return HealthWriteService.instance.keepFullerSleep(
        dayKey: dayKey, hours: hours, owner: owner, onlyRaise: onlyRaise);
  }

  final todayKey = sleepRowDateFor(wall);
  // Abroad the phone's day and the row's IST day differ for hours, and the
  // night before could then be raised to another night's hours.
  if (dayKeyOf(_phoneWall(wall)) == todayKey) {
    await keep(dayKeyOf(parseDayKey(todayKey)!.subtract(const Duration(days: 1))),
        _sixPm(wall, daysBack: 1),
        onlyRaise: true);
  }
  return keep(todayKey, _sixPm(wall), onlyRaise: false);
}
