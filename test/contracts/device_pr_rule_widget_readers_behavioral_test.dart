// OI-538 Landing 4e-i-b2a-i: the WIDGET readers of a row's PR state follow
// the device PR rule (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b2a-i", G). Pumps the REAL TrainScreen and DayDetailSheet on real
// Hive, with stored `is_pr` flags that CONTRADICT the rule:
//   * "Alpha <n>": a first log of its name, stored false; by the rule a PR.
//   * "Beta": 200 kg on 2025-01-06, then 50 kg on every seeded day, stored
//     true; by the rule never a PR after the first.
// Every reader shows the rule. Since 4e-i-b3-ii-a there is no switch: a
// stored `disable_device_pr_rule` value is ignored (the second run below), and
// no reader shows a stored flag (no getter, or a null one: no PR line).
// The provider, isPrOf and the receipt's lines:
// device_pr_rule_readers_behavioral_test.dart.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/device_pr_rule_widget_readers_behavioral_test.dart

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/day_detail_sheet.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';

import '../helpers/hive_test_setup.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';
import '../helpers/large_text.dart';

Directory? _dir;

DateTime get _todayNoon {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, 12);
}

DateTime get _thisMonday =>
    _todayNoon.subtract(Duration(days: _todayNoon.weekday - 1));
DateTime get _lastMonday => _thisMonday.subtract(const Duration(days: 7));

const _betaFirst = '2025-01-06';

Map<String, dynamic> _log(String name, String date, double kg,
        {required bool storedPr}) =>
    {
      'exercise_name': name,
      'date': date,
      'logging_type': 'weight_reps',
      'weight_kg': kg,
      'reps_completed': 5,
      'set_number': 1,
      'is_pr': storedPr,
      'updated_at_ms': 1,
      'workout_log_id': 'wlog_$date',
      'sets': [
        {'weight_kg': kg, 'reps': 5},
      ],
    };

Future<void> _putLog(String key, Map<String, dynamic> row) async {
  final wb = HiveService.instance.workoutBox;
  await wb.put(key, row);
  final date = row['date'] as String;
  final indexKey = 'exercise_log_index_$date';
  final index = List<String>.from((wb.get(indexKey) as List?) ?? const []);
  if (!index.contains(key)) index.add(key);
  await wb.put(indexKey, index);
}

/// Last week Mon = a completed workout (DONE, expands inline); Tue = a rest
/// row with logs (expands); Wed = a planned workout never done (the preview
/// sheet); today = a planned workout with logs (LOGGED SO FAR).
Future<void> _seed({bool staleSwitch = false}) async {
  final wb = HiveService.instance.workoutBox;
  await wb.clear();
  await HiveService.instance.coachBox.clear();
  if (staleSwitch) {
    await HiveService.instance.configBox.put('disable_device_pr_rule', true);
  } else {
    await HiveService.instance.configBox.delete('disable_device_pr_rule');
  }
  await HiveService.instance.userBox
      .put('progress', {'total_workouts_done': 1});
  await HiveService.instance.userBox
      .put('plan_start_date', istDateStr(_lastMonday));
  await wb.put('current_plan', {'focus': 'Test focus', 'name': 'Foundation'});
  for (var w = 0; w < 2; w++) {
    for (var i = 0; i < 7; i++) {
      final d = _lastMonday.add(Duration(days: w * 7 + i));
      final ds = istDateStr(d);
      final isToday = ds == istDateStr(_todayNoon);
      final isDone = w == 0 && i == 0;
      final isMissed = w == 0 && i == 2;
      final isWorkout = isToday || isDone || isMissed;
      await wb.put('schedule_$ds', {
        'date': ds,
        'week': w + 1,
        'day_of_week': i,
        'type': isWorkout ? 'workout' : 'rest',
        'workout_name': isToday
            ? 'Push Day'
            : isDone
                ? 'Legs Day'
                : isMissed
                    ? 'Pull Day'
                    : 'Rest Day',
        'workout_focus': 'Push',
        'status': isDone ? 'completed' : 'planned',
        'exercises': isWorkout
            ? [
                {'exercise_name': 'Gamma', 'sets': 3, 'reps': '5'},
              ]
            : <Map<String, dynamic>>[],
      });
    }
  }
  await _putLog('exlog_${_betaFirst}_beta', _log('Beta', _betaFirst, 200, storedPr: true));
  // The card lists records raised: the done day's Alpha has an earlier, lower one.
  await _putLog('exlog_${_betaFirst}_alpha',
      _log('Alpha done', _betaFirst, 30, storedPr: false));
  final days = {
    'done': _lastMonday,
    'rest': _lastMonday.add(const Duration(days: 1)),
    'missed': _lastMonday.add(const Duration(days: 2)),
    'today': _todayNoon,
  };
  for (final e in days.entries) {
    final ds = istDateStr(e.value);
    await _putLog('exlog_${ds}_alpha', _log('Alpha ${e.key}', ds, 40, storedPr: false));
    await _putLog('exlog_${ds}_beta', _log('Beta', ds, 50, storedPr: true));
  }
}

Future<ProviderContainer> _pumpTrain(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1024, 2400);
  addTearDown(tester.view.reset);
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWithValue('u'),
  ]);
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: const MaterialApp(home: TrainScreen()),
  ));
  await tester.pump();
  await tester.pump();
  return c;
}

Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// The `isPr` of the one log row named [name] on screen.
bool _rowIsPr(WidgetTester tester, String name) {
  final f = find.byWidgetPredicate(
      (w) => w is ExpandedExerciseLogRow && w.name == name);
  expect(f, findsOneWidget, reason: 'one "$name" log row');
  return tester.widget<ExpandedExerciseLogRow>(f).isPr;
}

const _dayLabels = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

void main() {
  testWidgets('fonts degrade before any Hive mock', (tester) async {
    // Every family, weight and style the Train rows, the day sheet and the
    // receipt sheet draw (a font first asked for after the path_provider mock
    // fails loudly instead of degrading, CLAUDE.md 4.9).
    final bases = [
      AppTypography.h1, AppTypography.h2, AppTypography.h3,
      AppTypography.display, AppTypography.displayItalicAccent,
      AppTypography.numeric, AppTypography.buttonLabel, AppTypography.titleM,
      AppTypography.titleS, AppTypography.body, AppTypography.bodySm,
      AppTypography.bodyL, AppTypography.bodyM, AppTypography.mono,
      AppTypography.monoXs,
    ];
    const weights = [
      FontWeight.w300, FontWeight.w400, FontWeight.w500, FontWeight.w600,
      FontWeight.w700, FontWeight.w800, FontWeight.w900,
    ];
    await tester.pumpWidget(MaterialApp(
      home: SingleChildScrollView(
        child: Column(children: [
          for (final b in bases)
            for (final w in weights)
              for (final st in FontStyle.values)
                Text('a', style: b.copyWith(fontWeight: w, fontStyle: st)),
        ]),
      ),
    ));
  });

  tearDownAll(() async {
    if (_dir != null) await tearDownHiveForTests(_dir!);
  });

  Future<void> open(WidgetTester tester, {bool staleSwitch = false}) async {
    _dir ??= await tester.runAsync(setUpHiveForTests);
    await tester.runAsync(() => _seed(staleSwitch: staleSwitch));
  }

  for (final staleSwitch in [false, true]) {
    final mode = staleSwitch
        ? 'the rule, a stored disable_device_pr_rule ignored (4e-i-b3-ii-a)'
        : 'the rule';
    // Alpha is a PR and Beta is not, whatever the stored flags say.
    const alpha = true;
    const beta = false;

    group(mode, () {
      testWidgets('the DONE day expansion (getExerciseLogsForDate rows)',
          (tester) async {
        await open(tester, staleSwitch: staleSwitch);
        final c = await _pumpTrain(tester);
        c.read(selectedWeekProvider.notifier).select(1);
        await tester.pump();
        await tester.tap(find.text(_dayLabels[0]));
        await tester.pump();
        expect(_rowIsPr(tester, 'Alpha done'), alpha);
        expect(_rowIsPr(tester, 'Beta'), beta);
        await _done(tester);
      });

      testWidgets('the logged REST day expansion (keyed day read)',
          (tester) async {
        await open(tester, staleSwitch: staleSwitch);
        final c = await _pumpTrain(tester);
        c.read(selectedWeekProvider.notifier).select(1);
        await tester.pump();
        await tester.tap(find.text(_dayLabels[1]));
        await tester.pump();
        expect(_rowIsPr(tester, 'Alpha rest'), alpha);
        expect(_rowIsPr(tester, 'Beta'), beta);
        await _done(tester);
      });

      testWidgets('today\'s LOGGED SO FAR (planned expansion)', (tester) async {
        await open(tester, staleSwitch: staleSwitch);
        final c = await _pumpTrain(tester);
        c.read(expandedDayProvider.notifier).toggle(_todayNoon.weekday - 1);
        await tester.pump();
        expect(_rowIsPr(tester, 'Alpha today'), alpha);
        expect(_rowIsPr(tester, 'Beta'), beta);
        await _done(tester);
      });

      testWidgets('the preview sheet\'s not-done rows', (tester) async {
        await open(tester, staleSwitch: staleSwitch);
        final c = await _pumpTrain(tester);
        c.read(selectedWeekProvider.notifier).select(1);
        await tester.pump();
        await tester.tap(find.text(_dayLabels[2]));
        await tester.pumpAndSettle();
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        expect(_rowIsPr(tester, 'Alpha missed'), alpha);
        expect(_rowIsPr(tester, 'Beta'), beta);
        await _done(tester);
      });
    });
  }

  group('a PR-list change re-renders an open Train row (B-pass N33, N34)', () {
    /// An earlier, heavier log of [name]: by the rule the seeded row is no
    /// longer a PR. Then the PR list is invalidated, as every writer does.
    Future<void> beatIt(WidgetTester tester, ProviderContainer c,
        String name) async {
      await tester.runAsync(() => _putLog('exlog_2024-12-30_${name.hashCode}',
          _log(name, '2024-12-30', 100, storedPr: false)));
      c.invalidate(allExercisePRsProvider);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('the DONE day expansion', (tester) async {
      await open(tester);
      final c = await _pumpTrain(tester);
      c.read(selectedWeekProvider.notifier).select(1);
      await tester.pump();
      await tester.tap(find.text(_dayLabels[0]));
      await tester.pump();
      expect(_rowIsPr(tester, 'Alpha done'), isTrue);
      await beatIt(tester, c, 'Alpha done');
      expect(_rowIsPr(tester, 'Alpha done'), isFalse);
      await _done(tester);
    });

    testWidgets('the logged REST day expansion', (tester) async {
      await open(tester);
      final c = await _pumpTrain(tester);
      c.read(selectedWeekProvider.notifier).select(1);
      await tester.pump();
      await tester.tap(find.text(_dayLabels[1]));
      await tester.pump();
      expect(_rowIsPr(tester, 'Alpha rest'), isTrue);
      await beatIt(tester, c, 'Alpha rest');
      expect(_rowIsPr(tester, 'Alpha rest'), isFalse);
      await _done(tester);
    });
  });

  group('the day sheet\'s View Workout Card', () {
    Future<void> openSheet(WidgetTester tester,
        DevicePrFlags? Function()? getter,
        {void Function()? beforeCard}) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1024, 2400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => DayDetailSheet.show(
                  context,
                  date: _lastMonday,
                  schedule: (HiveService.instance.workoutBox
                          .get('schedule_${istDateStr(_lastMonday)}') as Map?)
                      ?.cast<String, dynamic>(),
                  prFlags: getter,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      beforeCard?.call();
      final card = find.text('VIEW WORKOUT CARD');
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
    }

    testWidgets('ON through the getter: the rule\'s lines; the getter runs at '
        'the tap', (tester) async {
      await open(tester);
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('u'),
      ]);
      addTearDown(c.dispose);
      var calls = 0;
      // The getter answers OFF until the sheet is open: a getter read at
      // open (not at the tap) would show stale flags (B-pass N26).
      var armed = false;
      await openSheet(tester, () {
        calls++;
        return armed ? c.read(devicePrFlagsProvider) : null;
      }, beforeCard: () {
        expect(calls, 0, reason: 'the getter is not read when the sheet opens');
        armed = true;
      });
      expect(calls, 1);
      expect(find.textContaining('Alpha done — 40 kg'), findsOneWidget);
      expect(find.textContaining('Beta — 50 kg'), findsNothing);
      await _done(tester);
    });

    testWidgets('no getter, or a getter answering null: no PR line, never the '
        'stored flags (4e-i-b3-ii-a)', (tester) async {
      await open(tester);
      await openSheet(tester, null);
      expect(find.textContaining('Beta — 50'), findsNothing);
      expect(find.textContaining('Alpha done — 40'), findsNothing);
      await _done(tester);

      await openSheet(tester, () => null);
      expect(find.textContaining('Beta — 50'), findsNothing);
      expect(find.textContaining('Alpha done — 40'), findsNothing);
      await _done(tester);
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the receipt card PERSONAL RECORDS heading stays inside the card (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WorkoutReceiptCard(
              repaintKey: GlobalKey(),
              data: WorkoutReceiptData(
                date: DateTime(2026, 12, 20),
                workoutName: 'Push Day',
                exercises: const [
                  ReceiptExercise(
                      name: 'Bench Press', loggingType: 'weight_reps', sets: 3),
                ],
                totalVolumeKg: 1200,
                totalSets: 3,
                prs: const ['Bench Press 80 kg'],
                tagline: 'Iron keeps the score.',
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
    });
    final ours = reportsIn(reports, ['workout_receipt_card.dart']);
    expect(ours, isEmpty, reason: ours.join('\n'));
    final head = find.text('PERSONAL RECORDS');
    expect(head, findsOneWidget);
    expect(tester.getBottomRight(head).dx, lessThanOrEqualTo(320));
    expect(find.text('Bench Press 80 kg'), findsOneWidget);
  });

  testWidgets(
      'large text on a 320-wide phone: the day sheet VIEW WORKOUT CARD button stays inside the screen (scale 1.3)',
      (tester) async {
    await open(tester);
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => DayDetailSheet.show(
                  context,
                  date: _lastMonday,
                  schedule: (HiveService.instance.workoutBox
                          .get('schedule_${istDateStr(_lastMonday)}') as Map?)
                      ?.cast<String, dynamic>(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    });
    final ours = reportsIn(reports, ['day_detail_sheet.dart']);
    expect(ours, isEmpty, reason: ours.join('\n'));
    final card = find.text('VIEW WORKOUT CARD');
    expect(card, findsOneWidget, reason: 'the words are still there');
    expect(tester.getBottomRight(card).dx, lessThanOrEqualTo(320));
    final button = find.ancestor(of: card, matching: find.byType(InkWell)).first;
    expect(tester.getBottomRight(button).dx, lessThanOrEqualTo(320));
    expect(tester.getTopLeft(card).dx, greaterThanOrEqualTo(0));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
