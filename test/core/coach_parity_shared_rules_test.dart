// OI-538 Landing 3b B-pass folds (diagnose c7d4e2): the edges of the shared
// rules the screens and the coach snapshot both call, which the first tests
// left unpinned (seat B: six mutants survived). Pure functions, no Hive
// (plus one source pin, presence only).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/meal_card_slot.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/core/utils/streak_freezes.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/nutrition/services/water_day.dart';

void main() {
  group('mealCardSlotOf: the stored meal_type alone', () {
    test('the four slots, any case', () {
      expect(mealCardSlotOf({'meal_type': 'Breakfast'}), 'breakfast');
      expect(mealCardSlotOf({'meal_type': 'LUNCH'}), 'lunch');
      expect(mealCardSlotOf({'meal_type': 'dinner'}), 'dinner');
      expect(mealCardSlotOf({'meal_type': 'snack'}), 'snack');
    });

    test('anything else is a snack, never dropped', () {
      for (final v in <Object?>[
        'snacks',
        'mid_morning',
        'brunch',
        '',
        null,
        3,
      ]) {
        expect(mealCardSlotOf({'meal_type': v}), 'snack', reason: '$v');
      }
      expect(mealCardSlotOf(const {}), 'snack');
    });

    test('a display label never overrides the stored type', () {
      expect(
        mealCardSlotOf({'meal_type': 'lunch', 'meal_type_label': 'dinner'}),
        'lunch',
      );
      expect(
        mealCardSlotOf({'meal_type': 'lunch', 'meal_type_label': ''}),
        'lunch',
      );
    });
  });

  group('stripWeek: seven days, Monday to Sunday of the IST week', () {
    Map<String, dynamic>? noRows(DateTime _) => null;

    void expectWeek(List<StripDay> week, DateTime monday, int todayIndex) {
      expect(week, hasLength(7));
      for (var i = 0; i < 7; i++) {
        final d = monday.add(Duration(days: i));
        expect(
          [week[i].date.year, week[i].date.month, week[i].date.day],
          [d.year, d.month, d.day],
          reason: 'day $i',
        );
        expect(week[i].isToday, i == todayIndex, reason: 'isToday $i');
      }
      expect(week.first.date.weekday, DateTime.monday);
      expect(week.last.date.weekday, DateTime.sunday);
    }

    test('Sunday 23:59 IST is the last day of its week', () {
      // 2026-11-29 23:59 IST = 18:29 UTC.
      expectWeek(
        stripWeek(noRows, DateTime.utc(2026, 11, 29, 18, 29)),
        DateTime(2026, 11, 23),
        6,
      );
    });

    test('Monday 00:00 IST starts the next week, across a month end', () {
      // 2026-11-30 00:00 IST = 2026-11-29 18:30 UTC; the week runs into December.
      expectWeek(
        stripWeek(noRows, DateTime.utc(2026, 11, 29, 18, 30)),
        DateTime(2026, 11, 30),
        0,
      );
    });
  });

  test('planTrainsOn(day key) is what the strip of its week draws', () {
    // Rows of every state; the day after each Sunday has none.
    Map<String, dynamic>? rowFor(DateTime d) => switch (d.day % 7) {
          0 => null,
          1 => {'type': 'workout', 'status': 'planned'},
          2 => {'type': 'workout', 'status': 'completed'},
          3 => {'type': 'rest', 'status': 'rest'},
          4 => {'type': 'workout', 'status': 'skipped'},
          5 => {'type': 'rest', 'status': 'completed'},
          _ => {'type': 'workout', 'status': 'rest'},
        };
    final seen = <CalendarDayStatus>{};
    for (var i = 0; i < 370; i++) {
      final now = DateTime.utc(2026, 1, 1, 6).add(Duration(days: i));
      for (final day in stripWeek(rowFor, now)) {
        final d = day.date;
        final key = dayKeyOf(DateTime.utc(d.year, d.month, d.day));
        expect(
            planTrainsOn(key, rowFor, now),
            switch (day.status) {
              CalendarDayStatus.completed ||
              CalendarDayStatus.planned ||
              CalendarDayStatus.missed =>
                true,
              CalendarDayStatus.rest => false,
              CalendarDayStatus.none => null,
            },
            reason: '$key at $now');
        seen.add(day.status);
      }
    }
    expect(seen, CalendarDayStatus.values.toSet());
    expect(planTrainsOn('no day', rowFor, DateTime.utc(2026)), isNull);
  });

  group('weightEntriesOf: only real weigh-ins', () {
    test('a weight of 0, a row with no date and a non-number weight are '
        'left out; a decimal weight stays', () {
      final out = weightEntriesOf({
        'weight_2026-11-01': {
          'type': 'weight_log',
          'date': '2026-11-01',
          'weight_kg': 0,
        },
        'weight_2026-11-02': {'type': 'weight_log', 'weight_kg': 74.0},
        'weight_2026-11-03': {
          'type': 'weight_log',
          'date': '',
          'weight_kg': 74.0,
        },
        'weight_2026-11-04': {
          'type': 'weight_log',
          'date': '2026-11-04',
          'weight_kg': '74',
        },
        'weight_2026-11-05': {
          'type': 'weight_log',
          'date': '2026-11-05',
          'weight_kg': 73.5,
        },
      });
      expect([for (final e in out) (e.date, e.weight)], [('2026-11-05', 73.5)]);
    });
  });

  group('value types', () {
    test(
      'fiberTargetOf keeps a decimal target; a non-number is the default',
      () {
        expect(fiberTargetOf({'fiber_grams': 27.5}), 27.5);
        expect(fiberTargetOf({'fiber_grams': 35}), 35.0);
        expect(fiberTargetOf({'fiber_grams': '35'}), 30.0);
        expect(fiberTargetOf(null), 30.0);
      },
    );

    test('todayStepsOf reads a decimal step count; no row is 0 (Home) and '
        'null (Profile)', () {
      final rows = [
        {'type': 'step_log', 'date': '2026-12-01', 'steps': 5000.0},
      ];
      expect(todayStepsOf(rows, '2026-12-01'), 5000);
      expect(todayStepLogOf(rows, '2026-12-01'), 5000);
      expect(todayStepsOf(rows, '2026-12-02'), 0);
      expect(todayStepLogOf(rows, '2026-12-02'), isNull);
      // Delta seat F1: today's row with a non-number count is "no data" on
      // Profile and 0 on Home, never a parsed String.
      final bad = [
        {'type': 'step_log', 'date': '2026-12-01', 'steps': '5000'},
      ];
      expect(todayStepLogOf(bad, '2026-12-01'), isNull);
      expect(todayStepsOf(bad, '2026-12-01'), 0);
    });

    test(
      'the Diet chart reads the fiber target through fiberTargetOf (PRESENCE '
      'only: nothing writes fiber_grams, so every real profile reads 30 and '
      'no behaviour can tell the copies apart)',
      () {
        final src = File(
          'lib/features/nutrition/screens/diet_plan_screen.dart',
        ).readAsStringSync();
        expect(src.contains("'fiber_grams'"), isFalse);
        expect('fiberTargetOf('.allMatches(src).length, 2);
      },
    );

    test('shownStreakFreezes reads a decimal stock; a non-number is nothing '
        'stored', () {
      expect(
        shownStreakFreezes({'streak_freezes_available': 2.0}, isPro: true),
        2,
      );
      expect(
        shownStreakFreezes({'streak_freezes_available': '2'}, isPro: true),
        1,
      );
    });
  });
}
