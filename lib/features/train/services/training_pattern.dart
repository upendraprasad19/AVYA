// The usual training weekdays: one learned fact over completed-session days
// (docs/architecture/athlete-state.md; plan
// docs/plans/athlete-state-as1c-pattern.md, OI-719).
//
// Pure: no clock, no Hive, no Flutter. It imports the day-key helpers and the
// confidence type only, so a plain `dart` process can load it (the zone probe
// under test/fixtures/training_pattern_zone_probe.dart does). Every date here
// is a UTC calendar date built by `parseDayKey`: day arithmetic on it has no
// daylight-saving hour, in any device zone.
//
// Readers in lib/: the Captain's Log (`captainsLogProvider`, AS2b1) and the
// training-days suggestion (`training_days_proposal.dart`, AS5b-2).
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

/// The window: today and the 55 days before it (8 weeks, so each weekday
/// occurs exactly 8 times).
const int kPatternWindowDays = 56;

/// Under this many session days there is no fact.
const int kPatternLowSessions = 3;

/// The fact is usable (`medium`) from this many session days ...
const int kPatternUsableSessions = 6;

/// ... that cover at least this many days, first session to last.
const int kPatternUsableSpanDays = 21;

/// `high` from this many session days ...
const int kPatternHighSessions = 12;

/// ... that cover at least this many days.
const int kPatternHighSpanDays = 42;

/// A session today or in the 13 days before it keeps the fact above `low`.
const int kPatternRecentDays = 14;

/// A weekday is usual from this many sessions on it.
const int kUsualWeekdayMinSessions = 2;

/// The usual training weekdays and what they were read from.
typedef TrainingPattern = ({
  /// The earliest session day counted; null when none.
  String? fromDay,

  /// The latest session day counted; null when none.
  String? lastDay,

  /// Today; null only when the today key given is not a canonical day key.
  String? toDay,

  /// Days from [fromDay] to [lastDay], both included; 0 when none. The
  /// stretch the sessions cover: it does not grow while the user is idle.
  int spanDays,

  /// Days with a session in the window.
  int sessions,

  /// ISO weekday (1 = Monday) to its session days; only weekdays above 0.
  Map<int, int> byWeekday,

  /// ISO weekday to how often it came by from [fromDay] to the last counted
  /// day; only weekdays above 0.
  Map<int, int> occurrences,

  /// The usual weekdays, ascending ISO weekdays. Can be empty when the fact
  /// is usable: a reader shows the fact only when it is usable AND this is
  /// not empty.
  List<int> usualWeekdays,
  FactConfidence confidence,
});

/// [key] as a UTC calendar date when it is a CANONICAL day key, else null:
/// `parseDayKey` accepts it and writing the date back gives the same text.
/// (`parseDayKey` alone also accepts `2026-12- 5` and `2026-+1-05`, which no
/// writer produces; two spellings of one day would count twice in a set.)
DateTime? _canonicalDay(String key) {
  final date = parseDayKey(key);
  if (date == null || dayKeyOf(date) != key) return null;
  return date;
}

/// The day key of a stored row when it is a workout log, else null.
///
/// All of: the row is a Map, its `type` is exactly `workout_log` (an
/// `exlog_` row of the same box also carries a `date`), and its `date` is a
/// String that is a canonical day key. Never throws, whatever the row holds.
/// The day is the row's `date` (the IST day the session was logged for),
/// never the date of its `completed_at` stamp.
String? sessionDayOf(Object? wlogRow) {
  if (wlogRow is! Map) return null;
  if (wlogRow['type'] != 'workout_log') return null;
  final date = wlogRow['date'];
  if (date is! String) return null;
  return _canonicalDay(date) == null ? null : date;
}

/// The session days of [rows], in the order given; rows that are no session
/// are left out.
List<String> sessionDaysOf(Iterable<Object?> rows) => [
      for (final row in rows)
        if (sessionDayOf(row) case final day?) day,
    ];

const TrainingPattern _noToday = (
  fromDay: null,
  lastDay: null,
  toDay: null,
  spanDays: 0,
  sessions: 0,
  byWeekday: <int, int>{},
  occurrences: <int, int>{},
  usualWeekdays: <int>[],
  confidence: FactConfidence.notEnoughData,
);

/// The usual training weekdays of [sessionDays] as of [todayKey].
///
/// A session is a day: the kept days are the SET of the given keys that are
/// canonical day keys from `today - 55` to today, both included. Order and
/// repeats change nothing; [sessionDays] is read once and not changed.
///
/// A weekday is usual when it has at least [kUsualWeekdayMinSessions]
/// sessions AND was trained on at least half of its occurrences between the
/// first session day and the last counted day (today when today has a
/// session, else yesterday: a day that is not over is not a miss).
///
/// Confidence: under 3 sessions none; `high` from 12 sessions covering 42
/// days; `medium` from 6 covering 21; else `low`; and at most `low` once
/// there is no session today or in the 13 days before it.
TrainingPattern trainingPattern(Iterable<String> sessionDays, String todayKey) {
  final today = _canonicalDay(todayKey);
  if (today == null) return _noToday;
  final first = today.subtract(const Duration(days: kPatternWindowDays - 1));

  final kept = <DateTime>{};
  for (final key in sessionDays) {
    final day = _canonicalDay(key);
    if (day == null || day.isBefore(first) || day.isAfter(today)) continue;
    kept.add(day);
  }
  if (kept.isEmpty) {
    return (
      fromDay: null,
      lastDay: null,
      toDay: todayKey,
      spanDays: 0,
      sessions: 0,
      byWeekday: const <int, int>{},
      occurrences: const <int, int>{},
      usualWeekdays: const <int>[],
      confidence: FactConfidence.notEnoughData,
    );
  }

  final days = kept.toList()..sort();
  final fromDay = days.first;
  final lastDay = days.last;
  final sessions = days.length;
  final spanDays = lastDay.difference(fromDay).inDays + 1;

  final byWeekday = <int, int>{};
  for (final day in days) {
    byWeekday[day.weekday] = (byWeekday[day.weekday] ?? 0) + 1;
  }

  final lastCounted =
      lastDay == today ? today : today.subtract(const Duration(days: 1));
  final occurrences = <int, int>{};
  for (var d = fromDay;
      !d.isAfter(lastCounted);
      d = d.add(const Duration(days: 1))) {
    occurrences[d.weekday] = (occurrences[d.weekday] ?? 0) + 1;
  }
  final usual = <int>[
    for (var w = DateTime.monday; w <= DateTime.sunday; w++)
      if ((byWeekday[w] ?? 0) >= kUsualWeekdayMinSessions &&
          2 * (byWeekday[w] ?? 0) >= (occurrences[w] ?? 0))
        w,
  ];

  var confidence = sessions < kPatternLowSessions
      ? FactConfidence.notEnoughData
      : sessions >= kPatternHighSessions && spanDays >= kPatternHighSpanDays
          ? FactConfidence.high
          : sessions >= kPatternUsableSessions &&
                  spanDays >= kPatternUsableSpanDays
              ? FactConfidence.medium
              : FactConfidence.low;
  final recentFrom =
      today.subtract(const Duration(days: kPatternRecentDays - 1));
  if (confidence.usable && lastDay.isBefore(recentFrom)) {
    confidence = FactConfidence.low;
  }

  return (
    fromDay: dayKeyOf(fromDay),
    lastDay: dayKeyOf(lastDay),
    toDay: todayKey,
    spanDays: spanDays,
    sessions: sessions,
    byWeekday: Map.unmodifiable(byWeekday),
    occurrences: Map.unmodifiable(occurrences),
    usualWeekdays: List.unmodifiable(usual),
    confidence: confidence,
  );
}
