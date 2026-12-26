// OI-538 Landing 3a (S0): Home's week strip draws each day through the ONE
// rule `calendarDayStatusOf`, fed the row `getScheduleForDate` returns, with
// the real past / today flags. Before this landing no test read what the
// strip draws (mutants passing no row, or never "past", survived).
//
// Real Hive, rows written by `WorkoutWriteService.upsertScheduled`, the real
// `calendarWeekProvider`, the test clock on a Wednesday.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

import '../helpers/hive_test_setup.dart';

Future<void> _write(DateTime date, String type, String status,
    {bool exercises = true}) async {
  final r = await WorkoutWriteService.instance.upsertScheduled(
    date: date,
    entry: {
      'date': formatDateKey(date),
      'week': 1,
      'phase': 1,
      'type': type,
      'status': status,
      'workout_name': 'Day ${date.day}',
      'exercises': exercises
          ? [
              {
                'exercise_id': 'E001',
                'exercise_name': 'Bench Press',
                'logging_type': 'weight_reps',
                'sets': 3,
                'reps': '8-12',
                'rest_seconds': 90,
              }
            ]
          : <Map<String, dynamic>>[],
    },
    source: WriteSource.schedSwap,
  );
  expect(r.success, isTrue);
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('the strip draws each day by the one rule, with past and today',
      () async {
    // Wednesday 2 Dec 2026; the strip's week is Mon 30 Nov .. Sun 6 Dec.
    setTestClockTo(DateTime(2026, 12, 2, 10));
    final mon = DateTime(2026, 11, 30);
    DateTime d(int i) => mon.add(Duration(days: i));
    await _write(d(0), 'workout', 'planned'); // past, not done -> missed
    await _write(d(1), 'workout', 'completed'); // -> completed
    await _write(d(2), 'workout', 'planned'); // today -> planned
    await _write(d(3), 'workout', 'rest', exercises: false); // hybrid -> rest
    await _write(d(4), 'workout', 'pending'); // -> none
    await _write(d(5), 'workout', 'moved'); // read as no row -> none
    // Sunday: no row -> none.

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final days = container.read(calendarWeekProvider);

    expect(days.map((e) => e.status).toList(), [
      CalendarDayStatus.missed,
      CalendarDayStatus.completed,
      CalendarDayStatus.planned,
      CalendarDayStatus.rest,
      CalendarDayStatus.none,
      CalendarDayStatus.none,
      CalendarDayStatus.none,
    ]);
    expect(days.map((e) => e.isToday).toList(),
        [false, false, true, false, false, false, false]);
  });
}
