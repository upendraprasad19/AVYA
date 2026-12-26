// AS1c1 (OI-704): the training hour moved into one pure file. In an IST
// process the moved rules must give exactly what the three bodies they
// replace gave: the repository walk, the notifier's median, and the
// streak-warning decision. The reference copies below are those bodies as
// they stood at 3fd846e03 (workout_repository.dart:889-902,
// home_provider.dart:431-443 and :465-481), with the one clock read of the
// third passed in as a parameter.
//
// This file proves "nothing changes in IST". It CANNOT prove the fix: in an
// IST process the old and the new hour agree by construction. That proof is
// test/contracts/training_hour_zone_probe_test.dart.
//
// Plan: docs/plans/athlete-state-as1c1.md (T1).
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/training_hour.dart';

// ── Reference copies (the base bodies) ──────────────────────────────────────

List<int> baseHours(List<Map<String, dynamic>> logs, {int limit = 10}) {
  final hours = <int>[];
  for (final log in logs) {
    final completedAtRaw = log['completed_at'] as String?;
    if (completedAtRaw == null || completedAtRaw.isEmpty) continue;
    final completedAt = DateTime.tryParse(completedAtRaw);
    if (completedAt == null) continue;
    hours.add(completedAt.toLocal().hour);
    if (hours.length >= limit) break;
  }
  return hours;
}

int baseMedianHour(List<int> hours) {
  final int medianHour;
  if (hours.length < 3) {
    medianHour = 19;
  } else {
    final sorted = [...hours]..sort();
    final mid = sorted.length ~/ 2;
    medianHour = sorted.length.isOdd
        ? sorted[mid]
        : ((sorted[mid - 1] + sorted[mid]) / 2).round();
  }
  return medianHour;
}

bool baseEvaluate({
  required int streakDays,
  required bool isWorkoutDayToday,
  required bool isTodayCompleted,
  required int medianWorkoutHour,
  required int currentHour, // the base read `DateTime.now().hour` here
}) {
  if (streakDays == 0) return false;
  if (!isWorkoutDayToday) return false;
  if (isTodayCompleted) return false;

  final rawThreshold = medianWorkoutHour + 3;
  final thresholdHour = rawThreshold.clamp(18, 23);
  return currentHour >= thresholdHour;
}

// ── Stored forms ────────────────────────────────────────────────────────────

String _two(int n) => n.toString().padLeft(2, '0');

/// The IST wall clock of [utc], as `YYYY-MM-DDTHH:MM:SS` with no zone.
String istWall(DateTime utc, {String sep = 'T'}) {
  final ist = utc.add(const Duration(hours: 5, minutes: 30));
  return '${ist.year.toString().padLeft(4, '0')}-${_two(ist.month)}-'
      '${_two(ist.day)}$sep${_two(ist.hour)}:${_two(ist.minute)}:'
      '${_two(ist.second)}';
}

/// Every stored form of one instant that a writer can produce (F1), by name.
Map<String, Object?> formsOf(DateTime utc) => {
      'Z': utc.toIso8601String(),
      '+00:00': utc.toIso8601String().replaceFirst('Z', '+00:00'),
      '+05:30': '${istWall(utc)}+05:30',
      'no zone': istWall(utc),
      'space': istWall(utc, sep: ' '),
      'date only': istWall(utc).substring(0, 10),
    };

const _unreadable = <Object?>['', null, 'x', '19:10'];

Map<String, dynamic> row(Object? completedAt, {bool dated = true}) => {
      'type': 'workout_log',
      if (dated) 'date': '2026-12-01',
      'completed_at': completedAt,
    };

void main() {
  setUpAll(() {
    // The base read the DEVICE zone. Its answers equal the IST rule's only in
    // an IST process, so the comparison is meaningless anywhere else.
    expect(DateTime(2026, 12, 1, 12).timeZoneOffset,
        const Duration(hours: 5, minutes: 30),
        reason: 'run with TZ=Asia/Kolkata (CI pins it): this file compares '
            'the IST rule with code that read the device zone');
  });

  test('(a) one stored value: the IST hour is the base hour, form by form', () {
    var compared = 0;
    final hoursSeen = <int>{};
    final instants = <DateTime>[
      for (var h = 0; h < 24; h++)
        for (final m in const [0, 29, 30, 59]) DateTime.utc(2026, 6, 15, h, m),
      // The last day of a year, either side of the IST year change.
      DateTime.utc(2026, 12, 31, 18, 29),
      DateTime.utc(2026, 12, 31, 18, 30),
      DateTime.utc(2026, 12, 31, 23, 59),
      // A leap day.
      DateTime.utc(2028, 2, 29, 20, 15),
    ];
    for (final utc in instants) {
      formsOf(utc).forEach((name, value) {
        final base = baseHours([row(value)]);
        expect(base.length, 1, reason: '$name $value');
        expect(istHourOfCompletion(value), base.single,
            reason: '$name $value');
        hoursSeen.add(base.single);
        compared++;
      });
      // Three of the forms name the same instant: one IST hour.
      final ist = utc.add(const Duration(hours: 5, minutes: 30)).hour;
      for (final name in const ['Z', '+00:00', '+05:30', 'no zone', 'space']) {
        expect(istHourOfCompletion(formsOf(utc)[name]), ist,
            reason: '$name of $utc');
      }
      expect(istHourOfCompletion(formsOf(utc)['date only']), 0);
    }
    for (final value in _unreadable) {
      expect(baseHours([row(value)]), isEmpty, reason: '$value');
      expect(istHourOfCompletion(value), isNull, reason: '$value');
      compared++;
    }
    expect(compared, instants.length * 6 + _unreadable.length);
    expect(hoursSeen, {for (var h = 0; h < 24; h++) h});
  });

  test('(b) the walk: generated row lists and every limit', () {
    var lists = 0, nonEmpty = 0, cut = 0, skipped = 0;
    for (var seed = 0; seed < 300; seed++) {
      final rnd = Random(seed);
      final n = rnd.nextInt(26); // 0 to 25 rows
      final rows = <Map<String, dynamic>>[];
      var readable = 0;
      for (var i = 0; i < n; i++) {
        final utc = DateTime.utc(2026, 1 + rnd.nextInt(12), 1 + rnd.nextInt(28),
            rnd.nextInt(24), rnd.nextInt(60), rnd.nextInt(60));
        final Object? value;
        if (rnd.nextInt(5) == 0) {
          value = _unreadable[rnd.nextInt(_unreadable.length)];
          skipped++;
        } else {
          final forms = formsOf(utc).values.toList();
          value = forms[rnd.nextInt(forms.length)];
          readable++;
        }
        rows.add(row(value, dated: rnd.nextInt(4) != 0));
      }
      for (final limit in const [-1, 0, 1, 3, 10, 11]) {
        final base = baseHours(rows, limit: limit);
        expect(recentCompletionHours(rows, limit: limit), base,
            reason: 'seed $seed limit $limit');
        if (base.isNotEmpty) nonEmpty++;
        if (readable > base.length) cut++;
      }
      // The default limit is the base default.
      expect(recentCompletionHours(rows), baseHours(rows), reason: 'seed $seed');
      lists++;
    }
    expect(lists, 300);
    // The grid is not empty of what it is for.
    expect(nonEmpty, greaterThan(1000));
    expect(cut, greaterThan(500));
    expect(skipped, greaterThan(500));
    // A limit under 1 still gives one hour, as the base did.
    final three = [
      row('2026-12-01T10:00:00Z'),
      row('2026-12-01T11:00:00Z'),
      row('2026-12-01T12:00:00Z'),
    ];
    expect(baseHours(three, limit: 0), [15]);
    expect(recentCompletionHours(three, limit: 0), [15]);
    expect(recentCompletionHours(three, limit: -1), [15]);
  });

  test('(c) the usual hour: the base median, for every list', () {
    var compared = 0, belowBar = 0, halves = 0;
    void check(List<int> hours) {
      final before = [...hours];
      expect(usualTrainingHour(hours) ?? 19, baseMedianHour(hours),
          reason: '$hours');
      expect(hours, before, reason: 'the input list was changed: $before');
      if (hours.length < 3) {
        expect(usualTrainingHour(hours), isNull, reason: '$hours');
        belowBar++;
      } else {
        expect(usualTrainingHour(hours), isNotNull, reason: '$hours');
        final sorted = [...hours]..sort();
        if (sorted.length.isEven &&
            (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2])
                .isOdd) {
          halves++;
        }
      }
      compared++;
    }

    for (var seed = 0; seed < 300; seed++) {
      final rnd = Random(1000 + seed);
      for (var len = 0; len <= 11; len++) {
        check([for (var i = 0; i < len; i++) rnd.nextInt(24)]);
      }
    }
    for (final hand in const [
      <int>[],
      [7],
      [7, 23],
      [18, 19],
      [19, 19, 19],
      [18, 19, 20, 21], // 19.5 -> 20
      [6, 6, 7, 7], // 6.5 -> 7
      [0, 0, 1, 1], // 0.5 -> 1
      [22, 23, 23, 23],
      [23, 0, 5, 19, 19, 6, 6, 20, 21, 7], // unsorted, ten values
    ]) {
      check(hand);
    }
    expect(compared, 300 * 12 + 10);
    expect(belowBar, greaterThan(900));
    expect(halves, greaterThan(300));
  });

  test('(d) the streak warning: the base decision in all 4,608 cells', () {
    var cells = 0, due = 0;
    var atFloor = 0, belowFloor = 0, atCeiling = 0, exact = 0, zeroStreak = 0;
    for (var median = 0; median < 24; median++) {
      for (var current = 0; current < 24; current++) {
        for (final workoutDay in const [true, false]) {
          for (final completed in const [true, false]) {
            for (final streak in const [0, 5]) {
              final base = baseEvaluate(
                streakDays: streak,
                isWorkoutDayToday: workoutDay,
                isTodayCompleted: completed,
                medianWorkoutHour: median,
                currentHour: current,
              );
              expect(
                  streakWarningDue(
                    streakDays: streak,
                    isWorkoutDayToday: workoutDay,
                    isTodayCompleted: completed,
                    usualHour: median,
                    currentHour: current,
                  ),
                  base,
                  reason: 'median $median current $current workoutDay '
                      '$workoutDay completed $completed streak $streak');
              cells++;
              if (base) due++;
              if (streak == 0) zeroStreak++;
              final open = streak != 0 && workoutDay && !completed;
              if (open && median + 3 < 18 && current == 18) atFloor++;
              if (open && median + 3 < 18 && current == 17) belowFloor++;
              if (open && median + 3 > 23 && current == 23) atCeiling++;
              if (open && median + 3 == current) exact++;
            }
          }
        }
      }
    }
    expect(cells, 24 * 24 * 4 * 2);
    expect(cells, 4608);
    expect(zeroStreak, 2304);
    // Cells on both sides of every comparison.
    expect(due, greaterThan(0));
    expect(atFloor, 15); // medians 0 to 14, at 18: due
    expect(belowFloor, 15); // the same medians, at 17: not due
    expect(atCeiling, 3); // medians 21 to 23, at 23: due
    expect(exact, greaterThan(0));

    // A streak of -1 is a streak for both (the test is `== 0`, not `<= 0`).
    var negative = 0, negativeDue = 0;
    for (var median = 0; median < 24; median++) {
      for (var current = 0; current < 24; current++) {
        final base = baseEvaluate(
          streakDays: -1,
          isWorkoutDayToday: true,
          isTodayCompleted: false,
          medianWorkoutHour: median,
          currentHour: current,
        );
        expect(
            streakWarningDue(
              streakDays: -1,
              isWorkoutDayToday: true,
              isTodayCompleted: false,
              usualHour: median,
              currentHour: current,
            ),
            base,
            reason: 'streak -1 median $median current $current');
        negative++;
        if (base) negativeDue++;
      }
    }
    expect(negative, 576);
    expect(negativeDue, greaterThan(0));

    // No usual hour is the base's 19.
    for (var current = 0; current < 24; current++) {
      expect(
          streakWarningDue(
            streakDays: 5,
            isWorkoutDayToday: true,
            isTodayCompleted: false,
            usualHour: null,
            currentHour: current,
          ),
          baseEvaluate(
            streakDays: 5,
            isWorkoutDayToday: true,
            isTodayCompleted: false,
            medianWorkoutHour: 19,
            currentHour: current,
          ),
          reason: 'no usual hour, current $current');
    }
    // The from-hour is the base threshold for every median.
    for (var median = 0; median < 24; median++) {
      expect(streakWarningFromHour(median), (median + 3).clamp(18, 23),
          reason: 'median $median');
    }
    // Hours left: the banner's base expression.
    for (var hour = 0; hour < 24; hour++) {
      expect(streakWarningHoursLeft(hour), (23 - hour).clamp(0, 23),
          reason: 'hour $hour');
    }
  });
}
