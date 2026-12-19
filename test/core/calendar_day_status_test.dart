// OI-538 Landing 3a (S0): the ONE rule that draws a day on Home's week strip,
// shared with the coach snapshot's `weekly_sessions`.
//
// The expected values are a HAND-WRITTEN table derived from the strip's inline
// chain as it stood on main dde913c7 (`home_provider.dart:107-119`), never
// computed by calling the function under test. It pins behaviour across the
// move into `lib/core/utils/calendar_day_status.dart`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';

import '../helpers/hive_test_setup.dart';

typedef _Case = ({
  String label,
  Map<String, dynamic>? row,
  bool isPast,
  bool isToday,
  bool loggedFlag,
  CalendarDayStatus expected,
});

Map<String, dynamic> _row(String? type, String? status) => {
      if (type != null) 'type': type,
      if (status != null) 'status': status,
      'workout_name': 'Day',
    };

const _c = CalendarDayStatus.completed;
const _p = CalendarDayStatus.planned;
const _m = CalendarDayStatus.missed;
const _r = CalendarDayStatus.rest;
const _n = CalendarDayStatus.none;

final List<_Case> _table = [
  (label: 'no row', row: null, isPast: false, isToday: true, loggedFlag: false, expected: _n),
  (label: 'no row, past', row: null, isPast: true, isToday: false, loggedFlag: false, expected: _n),
  (label: 'workout completed', row: _row('workout', 'completed'), isPast: true, isToday: false, loggedFlag: false, expected: _c),
  (label: 'rest completed', row: _row('rest', 'completed'), isPast: false, isToday: true, loggedFlag: false, expected: _c),
  (label: 'logged completed, flag off', row: _row('logged', 'completed'), isPast: true, isToday: false, loggedFlag: false, expected: _c),
  (label: 'workout planned, future', row: _row('workout', 'planned'), isPast: false, isToday: false, loggedFlag: false, expected: _p),
  (label: 'workout planned, today', row: _row('workout', 'planned'), isPast: false, isToday: true, loggedFlag: false, expected: _p),
  (label: 'workout planned, past', row: _row('workout', 'planned'), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'workout planned, past and today', row: _row('workout', 'planned'), isPast: true, isToday: true, loggedFlag: false, expected: _p),
  (label: 'custom_template planned', row: _row('custom_template', 'planned'), isPast: false, isToday: false, loggedFlag: false, expected: _p),
  (label: 'custom_template planned, past', row: _row('custom_template', 'planned'), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'logged planned, flag off', row: _row('logged', 'planned'), isPast: false, isToday: false, loggedFlag: false, expected: _n),
  (label: 'logged planned, flag on', row: _row('logged', 'planned'), isPast: false, isToday: false, loggedFlag: true, expected: _p),
  (label: 'logged planned, past, flag on', row: _row('logged', 'planned'), isPast: true, isToday: false, loggedFlag: true, expected: _m),
  (label: 'logged rest, flag on', row: _row('logged', 'rest'), isPast: false, isToday: false, loggedFlag: true, expected: _r),
  (label: 'rest hybrid (workout, rest)', row: _row('workout', 'rest'), isPast: false, isToday: false, loggedFlag: false, expected: _r),
  (label: 'rest planned', row: _row('rest', 'planned'), isPast: false, isToday: false, loggedFlag: false, expected: _r),
  (label: 'rest rest', row: _row('rest', 'rest'), isPast: true, isToday: false, loggedFlag: false, expected: _r),
  (label: 'rest with no status', row: _row('rest', null), isPast: false, isToday: false, loggedFlag: false, expected: _r),
  (label: 'workout pending', row: _row('workout', 'pending'), isPast: false, isToday: false, loggedFlag: false, expected: _n),
  // Round 6: a past, not-done training day is missed whatever its status
  // (Train's week list); today or later it stays none.
  (label: 'workout skipped, past', row: _row('workout', 'skipped'), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'workout pending, past', row: _row('workout', 'pending'), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'workout paused, past', row: _row('workout', 'paused'), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'workout pending, today', row: _row('workout', 'pending'), isPast: false, isToday: true, loggedFlag: false, expected: _n),
  (label: 'workout with no status, past', row: _row('workout', null), isPast: true, isToday: false, loggedFlag: false, expected: _m),
  (label: 'rest hybrid, past', row: _row('workout', 'rest'), isPast: true, isToday: false, loggedFlag: false, expected: _r),
  (label: 'logged planned, past, flag off', row: _row('logged', 'planned'), isPast: true, isToday: false, loggedFlag: false, expected: _n),
  (label: 'workout with no status', row: _row('workout', null), isPast: false, isToday: false, loggedFlag: false, expected: _n),
  (label: 'no type, planned', row: _row(null, 'planned'), isPast: false, isToday: false, loggedFlag: false, expected: _n),
  (label: 'no type, planned, flag on', row: _row(null, 'planned'), isPast: false, isToday: false, loggedFlag: true, expected: _n),
  (label: 'no type, rest', row: _row(null, 'rest'), isPast: false, isToday: false, loggedFlag: false, expected: _r),
];

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  for (final c in _table) {
    test('strip day rule: ${c.label} -> ${c.expected.name}', () async {
      await HiveService.instance.configBox
          .put('enable_logged_counts_as_phase_training_day', c.loggedFlag);
      expect(
        calendarDayStatusOf(c.row, isPast: c.isPast, isToday: c.isToday),
        c.expected,
      );
    });
  }

  test('training day = completed, planned or missed; never rest or none', () {
    expect(isStripTrainingDay(CalendarDayStatus.completed), isTrue);
    expect(isStripTrainingDay(CalendarDayStatus.planned), isTrue);
    expect(isStripTrainingDay(CalendarDayStatus.missed), isTrue);
    expect(isStripTrainingDay(CalendarDayStatus.rest), isFalse);
    expect(isStripTrainingDay(CalendarDayStatus.none), isFalse);
  });
}
