// Unit 3C (OI-396, docs/plans/2026-11-16-generator-step3c-cardio-finisher.md §2.3): the FINISHER section on the screens.
//
// - Active workout: a keyed FINISHER section between the last exercise and the keyed COOL-DOWN, with its minutes
//   (`9 MIN`) beside the title and each row's own line (`3 rounds · 10`), never the timed renderer's digits.
// - Train's planned expansion: the same section and rows from the stored row, through the reader rule.
// - The locked-week preview line: `2 warm-up · 3 finisher · 3 cool-down exercises included`, shown for a
//   finisher-only day too.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/day_detail_sheet.dart';
import 'package:icanbefitter/features/train/providers/preview_plan_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/preview_workout_screen.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';

import 'log_exercise/card_harness.dart';
import '../../helpers/large_text.dart';

const _hiitRows = [
  ExerciseData(
      name: 'Burpees', sets: '3', reps: '10', loggingType: 'timed', category: 'finisher', detailText: '3 rounds · 10'),
  ExerciseData(
      name: 'Mountain Climbers',
      sets: '3',
      reps: '30s',
      loggingType: 'timed',
      category: 'finisher',
      detailText: '3 rounds · 30s'),
  ExerciseData(
      name: 'Jump Squats', sets: '3', reps: '10', loggingType: 'timed', category: 'finisher', detailText: '3 rounds · 10'),
];

const _walk = ExerciseData(name: 'Slow Walking', sets: '1', reps: '180', loggingType: 'timed');

final _storedHiit = [
  {'exercise_name': 'Burpees', 'logging_type': 'timed', 'sets': 3, 'reps': '10', 'rest_seconds': 0, 'duration_seconds': 120},
  {'exercise_name': 'Mountain Climbers', 'logging_type': 'timed', 'sets': 3, 'reps': '30s', 'rest_seconds': 0, 'duration_seconds': 120},
  {'exercise_name': 'Jump Squats', 'logging_type': 'timed', 'sets': 3, 'reps': '10', 'rest_seconds': 60, 'duration_seconds': 120},
];

void main() {
  // The Train screen (the preview-sheet group) renders more styles than the card harness warms up, so
  // this file renders every AppTypography style before Hive's path_provider mock exists.
  testWidgets('fonts degrade before any Hive mock', (tester) async {
    await renderFontsFirst(tester);
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        for (final s in [
          AppTypography.display,
          AppTypography.titleM,
          AppTypography.titleS,
          AppTypography.bodyL,
          AppTypography.bodyM,
          AppTypography.buttonLabel,
          AppTypography.displayItalicAccent,
          AppTypography.dmSansFamily(),
          AppTypography.frauncesFamily(),
        ])
          Text('x', style: s),
      ]),
    ));
  });
  tearDownAll(closeHive);

  group('active workout', () {
    testWidgets('FINISHER sits between the exercises and the cool-down, keyed, with its minutes and its own rows',
        (tester) async {
      await pumpScreen(tester, exercises: [exercise(name: 'Bench Press'), exercise(name: 'Barbell Row')], seed: (base) {
        return ActiveWorkoutData(
          workoutDay: WorkoutDayData(
            dayNumber: 1,
            name: 'Flip Day',
            exercises: base.exercises,
            finisher: _hiitRows,
            finisherSeconds: 540,
            cooldown: const [_walk],
          ),
          exercises: base.exercises,
        );
      });
      await scrollToFinish(tester);
      expect(find.byKey(const ValueKey('finisher_section')), findsOneWidget);
      expect(find.byKey(const ValueKey('cooldown_section')), findsOneWidget);
      expect(find.text('FINISHER'), findsOneWidget);
      expect(find.text('9 MIN'), findsOneWidget);
      expect(find.text('3 rounds · 10'), findsNWidgets(2));
      expect(find.text('3 rounds · 30s'), findsOneWidget);
      expect(find.textContaining('50m'), findsNothing);
      final finisherY = tester.getTopLeft(find.byKey(const ValueKey('finisher_section'))).dy;
      final cooldownY = tester.getTopLeft(find.byKey(const ValueKey('cooldown_section'))).dy;
      expect(finisherY, lessThan(cooldownY));
      await unmountScreen(tester);
    });

    for (final (reps, line) in [('20-40 min', '20-40 min'), ('10', '10 min')]) {
      testWidgets('a run planned as "$reps" says its unit once', (tester) async {
        await pumpScreen(tester, exercises: [
          ExerciseData(name: 'Rowing Machine', sets: '1', reps: reps, weight: '0kg', rest: '90s', loggingType: 'cardio'),
        ]);
        expect(find.textContaining('$line · 90s rest'), findsOneWidget);
        await unmountScreen(tester);
      });
    }

    // OI-760: the box of a carry asks for metres, so a plan in km says metres.
    testWidgets('a walk planned as "2 km" says 2000 m beside its metres box', (tester) async {
      await pumpScreen(tester, exercises: [
        ExerciseData(name: 'Incline Walk', sets: '1', reps: '2 km', weight: '0kg', rest: '90s', loggingType: 'distance'),
      ]);
      expect(find.textContaining('2000 m · 90s rest'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('no finisher: no section, the cool-down still shows', (tester) async {
      await pumpScreen(tester, exercises: [exercise(name: 'Bench Press')], seed: (base) {
        return ActiveWorkoutData(
          workoutDay: WorkoutDayData(dayNumber: 1, name: 'Flip Day', exercises: base.exercises, cooldown: const [_walk]),
          exercises: base.exercises,
        );
      });
      await scrollToFinish(tester);
      expect(find.byKey(const ValueKey('finisher_section')), findsNothing);
      expect(find.byKey(const ValueKey('cooldown_section')), findsOneWidget);
      await unmountScreen(tester);
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets(
          'large text on a 320-wide phone: the finisher header and its rows stay inside the screen (scale $scale)',
          (tester) async {
        useLargeTextPhone(tester, textScale: scale);
        final reports = await collectOverflows(() async {
          await pumpScreen(tester, exercises: [exercise(name: 'Bench Press')], seed: (base) {
            return ActiveWorkoutData(
              workoutDay: WorkoutDayData(
                dayNumber: 1,
                name: 'Flip Day',
                exercises: base.exercises,
                finisher: _hiitRows,
                finisherSeconds: 540,
                cooldown: const [_walk],
              ),
              exercises: base.exercises,
            );
          });
          useLargeTextPhone(tester, textScale: scale);
          await tester.pump();
          await scrollToFinish(tester);
        });
        final ours = reportsIn(reports, ['warmup_cooldown_section.dart']);
        expect(ours, isEmpty, reason: ours.join('\n'));
        final name = find.text('Mountain Climbers');
        final dose = find.text('3 rounds · 30s');
        expect(name, findsOneWidget);
        expect(dose, findsOneWidget);
        expect(tester.getBottomRight(dose).dx, lessThanOrEqualTo(320));
        // Too large for one line: the dose goes under the name.
        expect(tester.getTopLeft(dose).dy, greaterThanOrEqualTo(tester.getBottomLeft(name).dy - 0.5));
        await unmountScreen(tester);
      });
    }
  });

  group('Train planned expansion', () {
    testWidgets('today\'s stored finisher shows as a FINISHER section with its minutes and rows', (tester) async {
      await ensureHive(tester);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 12);
      final monday = today.subtract(Duration(days: today.weekday - 1));
      await tester.runAsync(() async {
        final wb = HiveService.instance.workoutBox;
        await wb.clear();
        await HiveService.instance.userBox.put('plan_start_date', istDateStr(monday));
        await HiveService.instance.userBox.put('profile', {'primary_goal': 'lose_fat', 'injuries': ['none']});
        await wb.put('current_plan', {'focus': 'Test focus', 'name': 'Foundation'});
        for (var i = 0; i < 7; i++) {
          final d = monday.add(Duration(days: i));
          final isToday = istDateStr(d) == istDateStr(today);
          await wb.put('schedule_${istDateStr(d)}', {
            'date': istDateStr(d),
            'week': 1,
            'day_of_week': i,
            'type': isToday ? 'workout' : 'rest',
            'workout_name': isToday ? 'Upper' : 'Rest Day',
            'workout_focus': 'Push',
            'status': 'planned',
            'exercises': isToday
                ? [
                    {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8'},
                  ]
                : <Map<String, dynamic>>[],
            if (isToday) 'finisher': _storedHiit,
          });
        }
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1024, 2400);
      addTearDown(tester.view.reset);
      final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue('u')]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: TrainScreen())));
      await tester.pump();
      await tester.pump();
      c.read(expandedDayProvider.notifier).toggle(today.weekday - 1);
      await tester.pump();
      final section = find.byKey(const ValueKey('finisher_section'));
      await tester.ensureVisible(section);
      expect(find.descendant(of: section, matching: find.text('FINISHER')), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('9 MIN')), findsOneWidget);
      await tester.tap(find.descendant(of: section, matching: find.text('FINISHER')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: section, matching: find.textContaining('3 rounds · 10')), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Train preview sheet (another day of the week; B-pass seat B F3)', () {
    testWidgets('a planned day\'s stored finisher shows as a FINISHER section above the COOL-DOWN, with its minutes and rows',
        (tester) async {
      await ensureHive(tester);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 12);
      final monday = today.subtract(Duration(days: today.weekday - 1));
      // Any day of this week but today (today's row expands inline instead of opening the sheet).
      final other = today.weekday == DateTime.wednesday ? monday : monday.add(const Duration(days: 2));
      await tester.runAsync(() async {
        final wb = HiveService.instance.workoutBox;
        await wb.clear();
        await HiveService.instance.userBox.put('plan_start_date', istDateStr(monday));
        await HiveService.instance.userBox.put('profile', {'primary_goal': 'lose_fat', 'injuries': ['none']});
        await wb.put('current_plan', {'focus': 'Test focus', 'name': 'Foundation'});
        for (var i = 0; i < 7; i++) {
          final d = monday.add(Duration(days: i));
          final isOther = istDateStr(d) == istDateStr(other);
          await wb.put('schedule_${istDateStr(d)}', {
            'date': istDateStr(d),
            'week': 1,
            'day_of_week': i,
            'type': isOther ? 'workout' : 'rest',
            'workout_name': isOther ? 'Finisher Day' : 'Rest Day',
            'workout_focus': 'Push',
            'status': 'planned',
            'exercises': isOther
                ? [
                    {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8'},
                    {'exercise_name': 'Zottman Run', 'logging_type': 'cardio', 'sets': 3, 'reps': '10', 'rest_seconds': 60},
                    {'exercise_name': 'Zottman Row', 'logging_type': 'cardio', 'sets': 1, 'reps': '20-40 min', 'rest_seconds': 60},
                    {'exercise_name': 'Zottman Carry', 'logging_type': 'distance', 'sets': 3, 'reps': '40 meters', 'rest_seconds': 60},
                  ]
                : <Map<String, dynamic>>[],
            if (isOther) 'finisher': _storedHiit,
            if (isOther) 'cooldown': [
              {'exercise_name': 'Slow Walking', 'logging_type': 'timed', 'sets': 1, 'reps': '180', 'duration_seconds': 180},
            ],
          });
        }
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1024, 2400);
      addTearDown(tester.view.reset);
      final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue('u')]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: TrainScreen())));
      await tester.pump();
      await tester.pump();
      // The week row shows the day's name in capitals.
      await tester.tap(find.text('FINISHER DAY'));
      await tester.pumpAndSettle();
      // OI-759: a time or a distance is not "10 reps", and says its unit once.
      for (final line in ['3 sets · 8 reps · 60s rest', '10 min · 60s rest', '20-40 min · 60s rest', '40 meters · 60s rest']) {
        expect(find.textContaining(line), findsOneWidget, reason: line);
      }
      final section = find.byKey(const ValueKey('finisher_section'));
      expect(section, findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('FINISHER')), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('9 MIN')), findsOneWidget);
      final finisherY = tester.getTopLeft(section).dy;
      final cooldownY = tester.getTopLeft(find.text('COOL-DOWN').last).dy;
      expect(finisherY, lessThan(cooldownY), reason: 'after the lifts, before the cool-down');
      await tester.tap(find.descendant(of: section, matching: find.text('FINISHER')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: section, matching: find.textContaining('3 rounds · 10')), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('the locked-week preview line', () {
    Future<void> pumpPreview(WidgetTester tester, Map<String, dynamic> workout) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [previewPlanProvider.overrideWith((ref, key) async => workout)],
        child: const MaterialApp(home: PreviewWorkoutScreen(phaseNumber: 'II', week: 5, day: 1)),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('warm-up, finisher and cool-down counts in one line', (tester) async {
      await ensureHive(tester);
      await pumpPreview(tester, {
        'name': 'Upper',
        'focus_text': 'x',
        'exercises': <Map<String, dynamic>>[],
        'warmup_count': 2,
        'finisher_count': 3,
        'cooldown_count': 3,
      });
      expect(find.text('2 warm-up · 3 finisher · 3 cool-down exercises included'), findsOneWidget);
    });

    testWidgets('a planned time or distance says its unit once', (tester) async {
      await ensureHive(tester);
      Map<String, dynamic> ex(String name, String type, String reps) => {'name': name, 'loggingType': type, 'sets': 3, 'reps': reps, 'restSeconds': 60};
      await pumpPreview(tester, {
        'name': 'Upper',
        'focus_text': 'x',
        'exercises': [
          ex('A', 'cardio', '20-40 min'), ex('B', 'cardio', '10'), ex('C', 'timed', '30-60 sec'), ex('D', 'timed', '45'), ex('E', 'distance', '40 meters'), ex('F', 'weight_reps', '8-12'), ex('G', 'distance', '2 km'),
        ],
      });
      for (final line in ['20-40 min', '10 min', '30-60 sec', '45 sec', '40 meters', '8-12 reps', '2000 m']) {
        expect(find.textContaining('3 sets · $line · 60s rest'), findsOneWidget, reason: line);
      }
    });

    testWidgets('Home\'s day sheet: a planned time says its unit once', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1024, 2400);
      addTearDown(tester.view.reset);
      await ensureHive(tester);
      Map<String, dynamic> ex(String name, String type, String reps) => {'exercise_name': name, 'logging_type': type, 'sets': 3, 'reps': reps, 'rest_seconds': 60};
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DayDetailSheet(date: DateTime(2031, 3, 5), schedule: {
                'type': 'workout',
                'status': 'planned',
                'workout_name': 'Upper',
                'exercises': [ex('A', 'cardio', '20-40 min'), ex('B', 'cardio', '10'), ex('C', 'timed', '30-60 sec'), ex('D', 'timed', '45'), ex('E', 'distance', '2 km')],
              }),
            ),
          ),
        ),
      ));
      for (final line in ['20-40 MIN', '10 MIN', '3 SETS \u00B7 30-60 SEC', '3 SETS \u00B7 45 SEC', '2000 m']) {
        expect(find.text('$line \u00B7 60S REST'), findsOneWidget, reason: line);
      }
    });

    testWidgets('a finisher-only day still shows the line', (tester) async {
      await ensureHive(tester);
      await pumpPreview(tester, {
        'name': 'Upper',
        'focus_text': 'x',
        'exercises': <Map<String, dynamic>>[],
        'warmup_count': 0,
        'finisher_count': 1,
        'cooldown_count': 0,
      });
      expect(find.text('1 finisher exercise included'), findsOneWidget, reason: 'one exercise in all: singular');
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the Train FINISHER section header, its count and minutes stay inside the screen (scale 1.3)',
      (tester) async {
    await ensureHive(tester);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    await tester.runAsync(() async {
      final wb = HiveService.instance.workoutBox;
      await wb.clear();
      await HiveService.instance.userBox.put('plan_start_date', istDateStr(monday));
      await HiveService.instance.userBox.put('profile', {'primary_goal': 'lose_fat', 'injuries': ['none']});
      await wb.put('current_plan', {'focus': 'Test focus', 'name': 'Foundation'});
      for (var i = 0; i < 7; i++) {
        final d = monday.add(Duration(days: i));
        final isToday = istDateStr(d) == istDateStr(today);
        await wb.put('schedule_${istDateStr(d)}', {
          'date': istDateStr(d),
          'week': 1,
          'day_of_week': i,
          'type': isToday ? 'workout' : 'rest',
          'workout_name': isToday ? 'Upper' : 'Rest Day',
          'workout_focus': 'Push',
          'status': 'planned',
          'exercises': isToday
              ? [
                  {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8'},
                ]
              : <Map<String, dynamic>>[],
          if (isToday) 'finisher': _storedHiit,
        });
      }
    });
    useLargeTextPhone(tester, textScale: 1.3);
    final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue('u')]);
    addTearDown(c.dispose);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: TrainScreen())));
      await tester.pump();
      await tester.pump();
      c.read(expandedDayProvider.notifier).toggle(today.weekday - 1);
      await tester.pump();
    });
    final ours = reportsIn(reports, ['collapsible_section.dart']);
    expect(ours, isEmpty, reason: ours.join('\n'));
    final section = find.byKey(const ValueKey('finisher_section'));
    await tester.ensureVisible(section);
    final title = find.descendant(of: section, matching: find.text('FINISHER'));
    final minutes = find.descendant(of: section, matching: find.text('9 MIN'));
    expect(title, findsOneWidget);
    expect(minutes, findsOneWidget);
    expect(tester.getBottomRight(title).dx, lessThanOrEqualTo(320));
    expect(tester.getBottomRight(minutes).dx, lessThanOrEqualTo(320));
    await tester.pumpWidget(const SizedBox());
  });
}
