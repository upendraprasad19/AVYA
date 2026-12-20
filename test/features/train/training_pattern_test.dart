// AS1c pattern (OI-719): the usual training weekdays, one pure rule.
// Plan: docs/plans/athlete-state-as1c-pattern.md (T1).
//
// Pure: no Hive, no clock. The answer is the same in every device zone, which
// test/contracts/training_pattern_zone_probe_test.dart proves in child
// processes; this file may run in any zone.
//
// A record that holds a Map is not `==` to another, so cases compare fields.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

// ── Helpers ─────────────────────────────────────────────────────────────────

String _two(int n) => n.toString().padLeft(2, '0');
String key(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// The day [n] days before the day key [today].
String back(String today, int n) {
  final p = today.split('-').map(int.parse).toList();
  return key(DateTime.utc(p[0], p[1], p[2]).subtract(Duration(days: n)));
}

/// [count] consecutive days ending [idle] days before [today], oldest first.
List<String> run(String today, {required int count, int idle = 0}) =>
    [for (var i = count - 1; i >= 0; i--) back(today, idle + i)];

const sun = '2026-12-20'; // a Sunday; the window starts Monday 2026-10-26
const mondays = [
  '2026-10-26', '2026-11-02', '2026-11-09', '2026-11-16', //
  '2026-11-23', '2026-11-30', '2026-12-07', '2026-12-14',
];

// ── A reference written another way ─────────────────────────────────────────
// Days are integers (days since 1970-01-01) from a hand-written civil-date
// formula; the window is a 56-slot boolean array. It shares no helper with
// the rule: no `parseDayKey`, no `DateTime`.

/// Days since 1970-01-01 of a proleptic Gregorian date.
int epochDay(int y, int m, int d) {
  final yy = m <= 2 ? y - 1 : y;
  final era = (yy >= 0 ? yy : yy - 399) ~/ 400;
  final yoe = yy - era * 400;
  final doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) ~/ 5 + d - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

const _monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
bool _leap(int y) => y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);

/// The epoch day of a strict `yyyy-MM-dd` text of digits, else null.
int? refDay(String s) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
  final y = int.parse(s.substring(0, 4));
  final m = int.parse(s.substring(5, 7));
  final d = int.parse(s.substring(8, 10));
  if (y < 1000 || m < 1 || m > 12 || d < 1) return null;
  final last = m == 2 && _leap(y) ? 29 : _monthDays[m - 1];
  if (d > last) return null;
  return epochDay(y, m, d);
}

/// ISO weekday of an epoch day (1970-01-01 was a Thursday).
int refWeekday(int e) => ((e + 3) % 7 + 7) % 7 + 1;

typedef Ref = ({
  int? fromIdx,
  int? lastIdx,
  bool hasToday,
  int span,
  int sessions,
  Map<int, int> byWeekday,
  List<int> usual,
  String confidence,
});

/// The rule again, slot by slot. Index 0 is `today - 55`, index 55 is today.
Ref reference(List<String> keys, String todayKey) {
  final t = refDay(todayKey);
  if (t == null) {
    return (
      fromIdx: null,
      lastIdx: null,
      hasToday: false,
      span: 0,
      sessions: 0,
      byWeekday: {},
      usual: [],
      confidence: 'notEnoughData',
    );
  }
  final slot = List<bool>.filled(56, false);
  for (final k in keys) {
    final e = refDay(k);
    if (e == null) continue;
    final idx = e - (t - 55);
    if (idx >= 0 && idx <= 55) slot[idx] = true;
  }
  final sessions = slot.where((b) => b).length;
  if (sessions == 0) {
    return (
      fromIdx: null,
      lastIdx: null,
      hasToday: true,
      span: 0,
      sessions: 0,
      byWeekday: {},
      usual: [],
      confidence: 'notEnoughData',
    );
  }
  final fromIdx = slot.indexOf(true);
  final lastIdx = slot.lastIndexOf(true);
  final span = lastIdx - fromIdx + 1;
  final counted = slot[55] ? 55 : 54;
  final usual = <int>[];
  final by = <int, int>{};
  for (var w = 1; w <= 7; w++) {
    var trained = 0, occurred = 0;
    for (var i = 0; i <= 55; i++) {
      if (refWeekday(t - 55 + i) != w) continue;
      if (slot[i]) trained++;
      if (i >= fromIdx && i <= counted) occurred++;
    }
    if (trained > 0) by[w] = trained;
    if (trained >= 2 && trained * 2 >= occurred) usual.add(w);
  }
  var confidence = 'low';
  if (sessions < 3) {
    confidence = 'notEnoughData';
  } else if (sessions >= 12 && span >= 42) {
    confidence = 'high';
  } else if (sessions >= 6 && span >= 21) {
    confidence = 'medium';
  }
  final idleDays = 55 - lastIdx; // 0 when the last session is today
  if (idleDays >= 14 && (confidence == 'high' || confidence == 'medium')) {
    confidence = 'low';
  }
  return (
    fromIdx: fromIdx,
    lastIdx: lastIdx,
    hasToday: true,
    span: span,
    sessions: sessions,
    byWeekday: by,
    usual: usual,
    confidence: confidence,
  );
}

void expectSame(List<String> keys, String todayKey, {required String why}) {
  final got = trainingPattern(keys, todayKey);
  final want = reference(keys, todayKey);
  expect(got.toDay, want.hasToday ? todayKey : null, reason: why);
  expect(got.fromDay,
      want.fromIdx == null ? null : back(todayKey, 55 - want.fromIdx!),
      reason: why);
  expect(got.lastDay,
      want.lastIdx == null ? null : back(todayKey, 55 - want.lastIdx!),
      reason: why);
  expect(got.spanDays, want.span, reason: why);
  expect(got.sessions, want.sessions, reason: why);
  expect(got.byWeekday, want.byWeekday, reason: why);
  expect(got.usualWeekdays, want.usual, reason: why);
  expect(got.confidence.name, want.confidence, reason: why);
}

void main() {
  group('the reference helpers are themselves right', () {
    test('epoch days and weekdays of known dates', () {
      expect(epochDay(1970, 1, 1), 0);
      expect(epochDay(2000, 3, 1), 11017);
      expect(epochDay(2026, 12, 20), DateTime.utc(2026, 12, 20)
          .difference(DateTime.utc(1970))
          .inDays);
      expect(refWeekday(epochDay(2026, 12, 20)), 7); // Sunday
      expect(refWeekday(epochDay(2026, 10, 26)), 1); // Monday
      expect(refWeekday(0), 4); // Thursday
      expect(refDay('2028-02-29'), isNotNull);
      expect(refDay('2026-02-29'), isNull);
      expect(refDay('2026-12- 5'), isNull);
    });

    test('the dates the cases name are what the comments say', () {
      expect(DateTime.utc(2026, 12, 20).weekday, DateTime.sunday);
      expect(back(sun, 55), '2026-10-26');
      for (final m in mondays) {
        expect(DateTime.parse('${m}T00:00:00Z').weekday, DateTime.monday);
      }
      expect(DateTime.utc(2026, 12, 16).weekday, DateTime.wednesday);
      expect(DateTime.utc(2026, 12, 14).weekday, DateTime.monday);
    });
  });

  group('today, the window, and what a session is', () {
    test('a today key that is not a canonical day key: every field empty',
        () {
      for (final bad in const [
        '',
        'today',
        '2026-02-30',
        '2026-12-20T10:00',
        '2026-12- 5',
        '2026-+1-05',
        '2026-12-+9',
      ]) {
        final p = trainingPattern(mondays, bad);
        expect(p.toDay, isNull, reason: bad);
        expect(p.fromDay, isNull, reason: bad);
        expect(p.lastDay, isNull, reason: bad);
        expect(p.spanDays, 0, reason: bad);
        expect(p.sessions, 0, reason: bad);
        expect(p.byWeekday, isEmpty, reason: bad);
        expect(p.usualWeekdays, isEmpty, reason: bad);
        expect(p.confidence, FactConfidence.notEnoughData, reason: bad);
      }
    });

    test('no session: today is still named, nothing else', () {
      for (final keys in const [
        <String>[],
        ['2026-10-25'], // the day before the window
        ['2026-12-21'], // tomorrow
        ['', 'x', '2026-02-30'],
      ]) {
        final p = trainingPattern(keys, sun);
        expect(p.toDay, sun, reason: '$keys');
        expect(p.fromDay, isNull, reason: '$keys');
        expect(p.lastDay, isNull, reason: '$keys');
        expect(p.spanDays, 0, reason: '$keys');
        expect(p.sessions, 0, reason: '$keys');
        expect(p.byWeekday, isEmpty, reason: '$keys');
        expect(p.usualWeekdays, isEmpty, reason: '$keys');
        expect(p.confidence, FactConfidence.notEnoughData, reason: '$keys');
      }
    });

    test('the window is today and the 55 days before it', () {
      expect(kPatternWindowDays, 56);
      // today - 55 is in, today - 56 is out.
      expect(trainingPattern([back(sun, 55)], sun).sessions, 1);
      expect(trainingPattern([back(sun, 56)], sun).sessions, 0);
      // today is in, tomorrow is out.
      expect(trainingPattern([sun], sun).sessions, 1);
      expect(trainingPattern(['2026-12-21'], sun).sessions, 0);
      // Both edges and nothing between.
      final p = trainingPattern([back(sun, 55), sun], sun);
      expect(p.sessions, 2);
      expect(p.fromDay, '2026-10-26');
      expect(p.lastDay, sun);
      expect(p.spanDays, 56);
    });

    test('a day counts once, however often and in whatever order it is named',
        () {
      final once = trainingPattern(['2026-12-14', '2026-12-07'], sun);
      final often = trainingPattern([
        '2026-12-07',
        for (var i = 0; i < 10; i++) '2026-12-14',
        '2026-12-07',
      ], sun);
      expect(often.sessions, 2);
      expect(often.byWeekday, {1: 2});
      expect(often.byWeekday, once.byWeekday);
      expect(often.fromDay, '2026-12-07');
      expect(often.lastDay, '2026-12-14');
      expect(often.usualWeekdays, once.usualWeekdays);
    });

    test('bad keys are ignored; a non-canonical spelling is a bad key', () {
      final p = trainingPattern(const [
        '',
        '2026-02-30',
        '2026-12-14T10:00',
        '2026-12-+9', // parseDayKey alone would read 2026-12-09
        '2026-12- 5', // ... and 2026-12-05
        '2026-+1-05',
        '2026-12-09', // the canonical key of the same day as the first odd one
        '2026-12-14',
      ], sun);
      expect(p.sessions, 2);
      expect(p.fromDay, '2026-12-09');
      expect(p.lastDay, '2026-12-14');
      expect(p.byWeekday, {3: 1, 1: 1});
      // The odd spelling alone is no session at all.
      expect(trainingPattern(const ['2026-12-+9', '2026-12- 5'], sun).sessions,
          0);
    });

    test('fromDay, lastDay and spanDays are of the sessions, not of today',
        () {
      // One session day, wherever it is: span 1.
      for (final day in ['2026-10-26', '2026-11-20', sun]) {
        final p = trainingPattern([day], sun);
        expect(p.fromDay, day);
        expect(p.lastDay, day);
        expect(p.spanDays, 1, reason: day);
      }
      // Three days in the middle, given out of order.
      final p = trainingPattern(
          const ['2026-11-12', '2026-11-10', '2026-11-20'], sun);
      expect(p.fromDay, '2026-11-10');
      expect(p.lastDay, '2026-11-20');
      expect(p.spanDays, 11);
      expect(p.toDay, sun);
    });

    test('byWeekday is by the day key, with no zero-count key', () {
      final p = trainingPattern(
          const ['2026-12-14', '2026-12-15', '2026-12-19', '2026-12-20'], sun);
      expect(p.byWeekday, {1: 1, 2: 1, 6: 1, 7: 1});
      expect(p.byWeekday.values.every((n) => n > 0), isTrue);
      expect(() => p.byWeekday[3] = 1, throwsUnsupportedError);
      expect(() => p.usualWeekdays.add(1), throwsUnsupportedError);
    });

    test('the input is read once and not changed', () {
      final fixed = List<String>.unmodifiable(['2026-12-14', '2026-12-07']);
      expect(trainingPattern(fixed, sun).sessions, 2);
      var reads = 0;
      Iterable<String> oneShot() sync* {
        reads++;
        yield '2026-12-14';
        yield '2026-12-07';
      }

      expect(trainingPattern(oneShot(), sun).sessions, 2);
      expect(reads, 1);
    });
  });

  group('the usual weekdays (the plan\'s worked examples)', () {
    test('(a) all 8 Mondays: Monday is usual', () {
      final p = trainingPattern(mondays, sun);
      expect(p.byWeekday, {1: 8});
      expect(p.usualWeekdays, [1]);
    });

    test('(b) 4 of the 8 Mondays, from the first: usual (the tie)', () {
      final p = trainingPattern(mondays.sublist(0, 4), sun);
      expect(p.fromDay, '2026-10-26');
      expect(p.byWeekday, {1: 4});
      expect(p.usualWeekdays, [1]); // 2 x 4 >= 8
    });

    test('(c) 3 of the 8 Mondays, from the first: not usual', () {
      final p = trainingPattern(mondays.sublist(0, 3), sun);
      expect(p.byWeekday, {1: 3});
      expect(p.usualWeekdays, isEmpty); // 2 x 3 < 8
    });

    test('(d) today a Wednesday without a session: Mondays since the first',
        () {
      const wed = '2026-12-16';
      final three = trainingPattern(
          const ['2026-11-30', '2026-12-07', '2026-12-14'], wed);
      expect(three.usualWeekdays, [1]); // 3 of 3
      final one = trainingPattern(const ['2026-11-30'], wed);
      expect(one.usualWeekdays, isEmpty); // under 2
      // Two of the three Mondays since the first: 4 >= 3.
      final two = trainingPattern(const ['2026-11-30', '2026-12-14'], wed);
      expect(two.usualWeekdays, [1]);
    });

    test('(e) today a Monday, trained today and last Monday', () {
      final p =
          trainingPattern(const ['2026-12-14', '2026-12-07'], '2026-12-14');
      expect(p.usualWeekdays, [1]); // occurrences 2, sessions 2
    });

    test('(f) every day of the window: all seven, ascending', () {
      final p = trainingPattern(run(sun, count: 56), sun);
      expect(p.sessions, 56);
      expect(p.usualWeekdays, [1, 2, 3, 4, 5, 6, 7]);
      expect(p.byWeekday, {for (var w = 1; w <= 7; w++) w: 8});
    });

    test('(g) two consecutive days once each: none', () {
      final p = trainingPattern(const ['2026-12-18', '2026-12-19'], sun);
      expect(p.usualWeekdays, isEmpty);
    });

    test('today without a session is not a miss; yesterday without one is',
        () {
      // Sundays 12-06 and 12-13 trained; today is Sunday 12-20, not trained.
      // Counted to yesterday: Sunday occurred twice, trained twice.
      final open = trainingPattern(const ['2026-12-06', '2026-12-13'], sun);
      expect(open.usualWeekdays, [7]);
      // A Monday later the missed Sunday 12-20 counts: 2 of 3, still usual
      // (4 >= 3); after a second missed Sunday (12-27) it is 2 of 4: a tie,
      // usual; after a third (2027-01-03), 2 of 5: not.
      expect(
          trainingPattern(const ['2026-12-06', '2026-12-13'], '2026-12-21')
              .usualWeekdays,
          [7]);
      expect(
          trainingPattern(const ['2026-12-06', '2026-12-13'], '2026-12-28')
              .usualWeekdays,
          [7]);
      expect(
          trainingPattern(const ['2026-12-06', '2026-12-13'], '2027-01-04')
              .usualWeekdays,
          isEmpty);
    });

    test('the usual list is ascending whatever order the days come in', () {
      final p = trainingPattern(const [
        '2026-12-19', '2026-12-12', // Saturdays
        '2026-12-14', '2026-12-07', // Mondays
        '2026-12-16', '2026-12-09', // Wednesdays
      ], sun);
      expect(p.usualWeekdays, [1, 3, 6]);
    });
  });

  group('confidence', () {
    /// [n] session days spread so the first and last are [span] days apart
    /// (span counted inclusive), the last one [idle] days before [today].
    List<String> spread(int n, int span, {int idle = 0, String today = sun}) {
      assert(n >= 2 && span >= n);
      final days = <String>{
        back(today, idle),
        back(today, idle + span - 1),
      };
      for (var i = 1; days.length < n; i++) {
        days.add(back(today, idle + i));
      }
      return days.toList();
    }

    FactConfidence of(List<String> keys, {String today = sun}) =>
        trainingPattern(keys, today).confidence;

    test('the constants', () {
      expect(kPatternLowSessions, 3);
      expect(kPatternUsableSessions, 6);
      expect(kPatternUsableSpanDays, 21);
      expect(kPatternHighSessions, 12);
      expect(kPatternHighSpanDays, 42);
      expect(kPatternRecentDays, 14);
      expect(kUsualWeekdayMinSessions, 2);
    });

    test('the helper builds what it says', () {
      final p = trainingPattern(spread(6, 21, idle: 3), sun);
      expect(p.sessions, 6);
      expect(p.spanDays, 21);
      expect(p.lastDay, back(sun, 3));
    });

    test('by sessions and span', () {
      expect(of([sun]), FactConfidence.notEnoughData);
      // One session is no fact wherever it sits in the window (D-3).
      for (final ago in [1, 13, 14, 20, 41, 55]) {
        expect(of([back(sun, ago)]), FactConfidence.notEnoughData,
            reason: 'one session $ago days back');
      }
      expect(of(spread(2, 30)), FactConfidence.notEnoughData);
      // Two sessions are no fact however far apart they are (CR-2): the
      // span never stands in for a session.
      expect(of(spread(2, 42)), FactConfidence.notEnoughData);
      expect(of(spread(2, 55)), FactConfidence.notEnoughData);
      expect(of(spread(2, 56)), FactConfidence.notEnoughData);
      expect(of(spread(2, 42, idle: 14)), FactConfidence.notEnoughData);
      expect(of([sun, back(sun, 55)]), FactConfidence.notEnoughData);
      expect(of(run(sun, count: 3)), FactConfidence.low);
      expect(of(spread(3, 50)), FactConfidence.low);
      expect(of(spread(5, 50)), FactConfidence.low);
      // medium: 6 sessions AND 21 days.
      expect(of(spread(6, 20)), FactConfidence.low);
      expect(of(spread(6, 21)), FactConfidence.medium);
      expect(of(spread(5, 21)), FactConfidence.low);
      expect(of(spread(11, 56)), FactConfidence.medium);
      // high: 12 sessions AND 42 days.
      expect(of(spread(12, 41)), FactConfidence.medium);
      expect(of(spread(12, 42)), FactConfidence.high);
      expect(of(spread(11, 42)), FactConfidence.medium);
      expect(of(spread(12, 20)), FactConfidence.low);
      expect(of(run(sun, count: 56)), FactConfidence.high);
    });

    test('recency: at most low from the 14th idle day', () {
      // A medium history.
      expect(of(spread(6, 21, idle: 13)), FactConfidence.medium);
      expect(of(spread(6, 21, idle: 14)), FactConfidence.low);
      // A high history (12 sessions over 42 days fits with 14 idle days).
      expect(of(spread(12, 42, idle: 13)), FactConfidence.high);
      expect(of(spread(12, 42, idle: 14)), FactConfidence.low);
      // Not enough data stays not enough data.
      expect(of(spread(2, 5, idle: 20)), FactConfidence.notEnoughData);
      // A low history stays low.
      expect(of(run(sun, count: 4, idle: 20)), FactConfidence.low);
    });

    test('a burst does not gain confidence while the user is idle', () {
      for (final idle in const [0, 13, 14]) {
        final p = trainingPattern(run(sun, count: 12, idle: idle), sun);
        expect(p.sessions, 12);
        expect(p.spanDays, 12, reason: 'idle $idle');
        expect(p.confidence, FactConfidence.low, reason: 'idle $idle');
      }
      // 6 sessions in 8 days, then 13 idle days.
      final six = [
        for (final i in const [0, 1, 3, 4, 6, 7]) back(sun, 13 + i),
      ];
      final p = trainingPattern(six, sun);
      expect(p.sessions, 6);
      expect(p.spanDays, 8);
      expect(p.confidence, FactConfidence.low);
    });

    test('a once-a-week user is medium from the sixth week, never high', () {
      for (var weeks = 1; weeks <= 8; weeks++) {
        final keys = mondays.sublist(8 - weeks);
        final want = weeks < 3
            ? FactConfidence.notEnoughData
            : weeks < 6
                ? FactConfidence.low
                : FactConfidence.medium;
        expect(of(keys), want, reason: '$weeks Mondays');
      }
    });

    test('Monday-Wednesday-Friday for 4 weeks, then idle', () {
      // Four full weeks ending Friday 2026-11-20.
      final keys = <String>[
        for (var w = 0; w < 4; w++)
          for (final offset in const [0, 2, 4])
            back('2026-11-20', 4 + 7 * (3 - w) - offset),
      ];
      expect(keys.length, 12);
      final last = trainingPattern(keys, '2026-11-20');
      expect(last.byWeekday, {1: 4, 3: 4, 5: 4});
      expect(last.spanDays, 26);
      expect(last.usualWeekdays, [1, 3, 5]);
      expect(last.confidence, FactConfidence.medium);
      // 13 idle days: still shown. 14: the weekdays are still "usual" by
      // share, and the confidence is what hides them.
      final d13 = trainingPattern(keys, '2026-12-03');
      expect(d13.usualWeekdays, [1, 3, 5]);
      expect(d13.confidence, FactConfidence.medium);
      final d14 = trainingPattern(keys, '2026-12-04');
      expect(d14.usualWeekdays, [1, 3, 5]);
      expect(d14.confidence, FactConfidence.low);
    });

    test('a usable fact can have no usual weekday (the stated limit)', () {
      // One stray session on the window's first day, five in the last week.
      final keys = [
        '2026-10-26',
        for (final d in const [14, 15, 16, 17, 18]) '2026-12-$d',
      ];
      final p = trainingPattern(keys, sun);
      expect(p.sessions, 6);
      expect(p.spanDays, 54);
      expect(p.confidence, FactConfidence.medium);
      // Monday: 2 sessions of 8 occurrences. The rest: once each.
      expect(p.byWeekday, {1: 2, 2: 1, 3: 1, 4: 1, 5: 1});
      expect(p.usualWeekdays, isEmpty);
    });
  });

  group('calendar edges', () {
    test('today at a month start, a year start and a leap day', () {
      for (final today in const ['2026-03-01', '2027-01-01', '2028-02-29']) {
        final keys = run(today, count: 56);
        final p = trainingPattern(keys, today);
        expect(p.sessions, 56, reason: today);
        expect(p.fromDay, back(today, 55), reason: today);
        expect(p.lastDay, today, reason: today);
        expect(p.usualWeekdays, [1, 2, 3, 4, 5, 6, 7], reason: today);
        expectSame(keys, today, why: today);
      }
      // The window of 2027-01-01 starts on 2026-11-07.
      expect(trainingPattern(['2026-11-07'], '2027-01-01').sessions, 1);
      expect(trainingPattern(['2026-11-06'], '2027-01-01').sessions, 0);
      // 2028-02-29 is a day key; 2027-02-29 is not.
      expect(trainingPattern(['2028-02-29'], '2028-03-01').sessions, 1);
      expect(trainingPattern(['2027-02-29'], '2027-03-01').sessions, 0);
    });
  });

  group('the stored row as a session day', () {
    test('a workout log row gives its date', () {
      expect(sessionDayOf({'type': 'workout_log', 'date': '2026-12-20'}),
          '2026-12-20');
      // The day is the `date`, never the stamp's date.
      expect(
          sessionDayOf({
            'type': 'workout_log',
            'date': '2026-12-20',
            'completed_at': '2026-12-19T20:00:00.000Z',
          }),
          '2026-12-20');
      // A Hive row is a Map<dynamic, dynamic>.
      expect(
          sessionDayOf(<dynamic, dynamic>{
            'type': 'workout_log',
            'date': '2026-01-05',
          }),
          '2026-01-05');
    });

    test('anything else is no session, and nothing throws', () {
      final notSessions = <Object?>[
        null,
        'a string',
        42,
        const <String>[],
        const <String, dynamic>{},
        // An exlog-shaped row: a date, no workout_log type.
        {'date': '2026-12-20', 'exercise_name': 'Squat'},
        {'type': 'exercise_log', 'date': '2026-12-20'},
        {'type': 'Workout_Log', 'date': '2026-12-20'},
        {'type': 7, 'date': '2026-12-20'},
        {'type': null, 'date': '2026-12-20'},
        {'type': 'workout_log'},
        {'type': 'workout_log', 'date': null},
        {'type': 'workout_log', 'date': 20261220},
        {'type': 'workout_log', 'date': DateTime.utc(2026, 12, 20)},
        {'type': 'workout_log', 'date': ''},
        {'type': 'workout_log', 'date': '2026-02-30'},
        {'type': 'workout_log', 'date': '2026-12-20T10:00:00'},
        {'type': 'workout_log', 'date': '2026-12- 5'},
        {'type': 'workout_log', 'date': '2026-+1-05'},
        // A date only in the stamp.
        {'type': 'workout_log', 'completed_at': '2026-12-20T10:00:00Z'},
      ];
      for (final row in notSessions) {
        expect(sessionDayOf(row), isNull, reason: '$row');
      }
      expect(sessionDaysOf(notSessions), isEmpty);
    });

    test('sessionDaysOf keeps the order given and drops the rest', () {
      expect(
          sessionDaysOf([
            {'type': 'workout_log', 'date': '2026-12-20'},
            {'date': '2026-12-19'},
            {'type': 'workout_log', 'date': '2026-12-18'},
            null,
            {'type': 'workout_log', 'date': '2026-12-20'},
          ]),
          ['2026-12-20', '2026-12-18', '2026-12-20']);
    });
  });

  group('against the reference', () {
    test('400 histories from fixed seeds, every field', () {
      var histories = 0;
      var usualSeen = 0, notUsualWithTwo = 0, ties = 0;
      var countedToday = 0, countedYesterday = 0;
      var cappedMedium = 0, cappedHigh = 0, emptyUsualUsable = 0;
      final levels = <String, int>{};
      const todays = [sun, '2026-11-20', '2027-01-01', '2028-02-29'];
      const bad = ['', 'x', '2026-02-30', '2026-12- 5', '2026-13-01'];

      void record(List<String> keys, String today) {
        expectSame(keys, today, why: 'history $histories');
        final r = reference(keys, today);
        levels[r.confidence] = (levels[r.confidence] ?? 0) + 1;
        if (r.usual.isNotEmpty) usualSeen++;
        if (r.sessions > 0) {
          final t = refDay(today)!;
          final counted = keys.any((k) => refDay(k) == t) ? 55 : 54;
          counted == 55 ? countedToday++ : countedYesterday++;
          for (final e in r.byWeekday.entries) {
            var occurred = 0;
            for (var i = r.fromIdx!; i <= counted; i++) {
              if (refWeekday(t - 55 + i) == e.key) occurred++;
            }
            if (e.value >= 2 && e.value * 2 == occurred) ties++;
            if (e.value >= 2 && e.value * 2 < occurred) notUsualWithTwo++;
          }
          final idle = 55 - r.lastIdx!;
          if (idle >= 14 && r.sessions >= 6 && r.span >= 21) {
            r.sessions >= 12 && r.span >= 42 ? cappedHigh++ : cappedMedium++;
            expect(r.confidence, 'low');
          }
          if (r.usual.isEmpty &&
              (r.confidence == 'medium' || r.confidence == 'high')) {
            emptyUsualUsable++;
          }
        }
        histories++;
      }

      // Random: 0 to 80 keys over the 70 days around the window.
      for (var seed = 0; seed < 200; seed++) {
        final rnd = Random(seed);
        final today = todays[seed % todays.length];
        final n = rnd.nextInt(81);
        final keys = <String>[
          for (var i = 0; i < n; i++)
            rnd.nextInt(100) < 15
                ? bad[rnd.nextInt(bad.length)]
                : back(today, rnd.nextInt(70) - 7),
        ]..shuffle(rnd);
        record(keys, today);
      }
      // Structured: a weekday set trained with a miss rate, from a start day,
      // with an idle tail.
      for (var seed = 0; seed < 200; seed++) {
        final rnd = Random(5000 + seed);
        final today = todays[seed % todays.length];
        final weekdays = <int>{
          for (var w = 1; w <= 7; w++)
            if (rnd.nextInt(7) < 3) w,
        };
        // Every fifth history is long, dense and just idle enough to be
        // capped (the rarest cell: a high history hidden by recency).
        final dense = seed % 5 == 0;
        if (dense) weekdays.addAll(const [1, 2, 4, 6]);
        final start = dense
            ? 55 + rnd.nextInt(9)
            : rnd.nextInt(64); // days back; may be before the window
        final idle = dense ? 13 + rnd.nextInt(3) : rnd.nextInt(24);
        final miss = dense ? rnd.nextInt(20) : rnd.nextInt(60);
        final keys = <String>[];
        for (var i = start; i >= idle; i--) {
          final k = back(today, i);
          final wd = refWeekday(refDay(k)!);
          if (weekdays.contains(wd) && rnd.nextInt(100) >= miss) keys.add(k);
        }
        if (rnd.nextBool() && keys.isNotEmpty) keys.add(keys.first);
        keys.shuffle(rnd);
        record(keys, today);
      }

      expect(histories, 400);
      // The set is not empty of what it is for.
      expect(usualSeen, greaterThan(100));
      expect(notUsualWithTwo, greaterThan(50));
      expect(ties, greaterThan(20));
      expect(countedToday, greaterThan(30));
      expect(countedYesterday, greaterThan(100));
      expect(cappedMedium, greaterThan(5));
      expect(cappedHigh, greaterThan(0));
      expect(emptyUsualUsable, greaterThan(0));
      for (final level in const ['notEnoughData', 'low', 'medium', 'high']) {
        expect(levels[level] ?? 0, greaterThan(10), reason: level);
      }
    });
  });
}
