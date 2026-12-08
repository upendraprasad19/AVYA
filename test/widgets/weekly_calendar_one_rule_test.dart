// OI-538 Landing 3a (amendment): the Home week strip the user SEES draws each
// day through the one rule `calendarDayStatusOf`, the rule the coach snapshot
// uses. Before, the widget re-derived each day and checked "planned" before
// "missed": a past workout never done (status stays `planned`) was drawn as a
// planned dumbbell, never as missed, while a past rest hybrid was drawn as
// missed. A past not-done day of any other status stays missed (Train's week
// list does the same; review round 6).
//
// Behavioural: the real widget over rows written by the real writer, the test
// clock on a Friday, one assertion per cell.
//
// HARNESS NOTE (root CLAUDE.md §4.9, GoogleFonts + path_provider): the first
// test warms the two fonts the strip uses before any Hive mock exists.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/weekly_calendar.dart';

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
  testWidgets('typography warmup — GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.monoXs),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('WeeklyCalendar draws the one strip rule', () {
    late Directory dir;

    setUp(() async {
      dir = await setUpHiveForTests();
    });

    tearDown(() async {
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    testWidgets('missed, rest hybrid, paused, completed, today, future hybrid',
        (tester) async {
      // Friday 4 Dec 2026; the strip's week is Mon 30 Nov .. Sun 6 Dec.
      setTestClockTo(DateTime(2026, 12, 4, 10));
      final mon = DateTime(2026, 11, 30);
      DateTime d(int i) => mon.add(Duration(days: i));
      await tester.runAsync(() async {
        await _write(d(0), 'workout', 'planned'); // past, never done
        await _write(d(1), 'workout', 'rest', exercises: false); // past hybrid
        await _write(d(2), 'workout', 'paused'); // past, a leftover status
        await _write(d(3), 'workout', 'completed'); // past, done
        await _write(d(4), 'workout', 'planned'); // today
        await _write(d(5), 'workout', 'rest', exercises: false); // future hybrid
        // Sunday: no row.
      });

      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: WeeklyCalendar())),
      ));
      await tester.pumpAndSettle();

      Finder inCell(int i, Finder f) =>
          find.descendant(of: find.byType(Expanded).at(i), matching: f);
      final missed = find.byIcon(Icons.remove);
      final rest = find.text('—');
      final done = find.byIcon(Icons.check);

      expect(find.byType(Expanded), findsNWidgets(7));
      // Monday: a past workout never done is MISSED (was a planned dumbbell).
      expect(inCell(0, missed), findsOneWidget);
      expect(inCell(0, find.byIcon(Icons.fitness_center)), findsNothing);
      // Tuesday: a past rest hybrid is REST (was missed).
      expect(inCell(1, rest), findsOneWidget);
      expect(inCell(1, missed), findsNothing);
      // Wednesday: a past leftover `paused` row stays missed (control: the
      // same before and after; Landing 1 relied on it).
      expect(inCell(2, missed), findsOneWidget);
      // Thursday: completed.
      expect(inCell(3, done), findsOneWidget);
      // Friday (today): planned, not missed: the gold dumbbell (B-pass 3a,
      // seat B, M3).
      expect(inCell(4, missed), findsNothing);
      expect(inCell(4, find.byIcon(Icons.fitness_center)), findsOneWidget);
      // Saturday: a future rest hybrid is REST (was blank).
      expect(inCell(5, rest), findsOneWidget);
      // Sunday: no row, nothing.
      expect(inCell(6, missed), findsNothing);
      expect(inCell(6, rest), findsNothing);
    });

    // B-pass 3a (seat B, M1 / M3 / M9): the joined-later mark, a future
    // planned day, and the row a tap hands to the day sheet.
    testWidgets('joined-later dot, future planned dumbbell, tap passes the row',
        (tester) async {
      setTestClockTo(DateTime(2026, 12, 4, 10));
      final mon = DateTime(2026, 11, 30);
      DateTime d(int i) => mon.add(Duration(days: i));
      await tester.runAsync(() async {
        // The pre-onboarding writer's row (workout_schedule_read_service.dart,
        // the "Joined later" fill): type rest, status rest, reason.
        final r = await WorkoutWriteService.instance.upsertScheduled(
          date: d(0),
          entry: {
            'date': formatDateKey(d(0)),
            'phase': 1,
            'week': 1,
            'day_of_week': 0,
            'type': 'rest',
            'workout_name': 'Joined later',
            'workout_focus': 'You joined AVYA mid-week',
            'exercises': <Map<String, dynamic>>[],
            'week_character': '',
            'status': 'rest',
            'reason': 'pre_onboarding',
            'completed_at': null,
            'is_swapped': false,
            'original_date': null,
          },
          source: WriteSource.planGenerator,
        );
        expect(r.success, isTrue);
        await _write(d(1), 'workout', 'rest', exercises: false); // plain rest
        await _write(d(5), 'workout', 'planned'); // future planned
      });

      DateTime? tappedDate;
      Map<String, dynamic>? tappedRow;
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: WeeklyCalendar(onDayTap: (date, row) {
              tappedDate = date;
              tappedRow = row;
            }),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      Finder inCell(int i, Finder f) =>
          find.descendant(of: find.byType(Expanded).at(i), matching: f);
      // Monday: the joined-later dot, not the rest dash.
      expect(inCell(0, find.byIcon(Icons.circle)), findsOneWidget);
      expect(inCell(0, find.text('—')), findsNothing);
      // Tuesday: a plain rest day keeps the dash and has no dot.
      expect(inCell(1, find.text('—')), findsOneWidget);
      expect(inCell(1, find.byIcon(Icons.circle)), findsNothing);
      // Saturday: a future planned day draws the dumbbell.
      expect(inCell(5, find.byIcon(Icons.fitness_center)), findsOneWidget);

      await tester.tap(find.byType(Expanded).at(5));
      await tester.pumpAndSettle();
      expect(tappedDate, isNotNull);
      expect(formatDateKey(tappedDate!), formatDateKey(d(5)));
      expect(tappedRow?['workout_name'], 'Day 5');
      expect(tappedRow?['status'], 'planned');
    });

    // Round 6 finding 2: a past swapped day that was not done takes the missed
    // styling. Since 7eebe2 it also keeps the missed indicator, and the swap is
    // the corner mark.
    testWidgets('a past swapped day not done: missed tint, missed mark, swap mark',
        (tester) async {
      setTestClockTo(DateTime(2026, 12, 4, 10));
      final mon = DateTime(2026, 11, 30);
      await tester.runAsync(() async {
        await _write(mon, 'workout', 'planned');
        final key = 'schedule_${formatDateKey(mon)}';
        final row = Map<String, dynamic>.from(
            HiveService.instance.workoutBox.get(key) as Map);
        await HiveService.instance.workoutBox
            .put(key, {...row, 'is_swapped': true});
      });

      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: WeeklyCalendar())),
      ));
      await tester.pumpAndSettle();

      final cell = find.byType(Expanded).at(0);
      expect(find.descendant(of: cell, matching: find.byIcon(Icons.swap_horiz)),
          findsOneWidget);
      expect(find.descendant(of: cell, matching: find.byIcon(Icons.remove)),
          findsOneWidget);
      expect(find.text('\u{1F504}'), findsNothing);
      final box = tester.widget<Container>(find
          .descendant(of: cell, matching: find.byType(Container))
          .first);
      final deco = box.decoration! as BoxDecoration;
      expect(deco.color, AppColors.bad.withValues(alpha: 0.08),
          reason: 'was the planned (transparent) background');
    });
  });
}
