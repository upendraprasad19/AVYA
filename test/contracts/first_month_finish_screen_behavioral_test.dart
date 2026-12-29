// First month, piece 1b (plan
// docs/plans/2026-12-29-first-month-1b-finish-headline.md): the finish screen's
// headline and numbers come from what FINISH saved.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/features/home/widgets/pending_promotion_gate.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/weekly_calendar.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/services/finish_moments.dart';
import 'package:icanbefitter/features/train/widgets/finish_medal.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/active_workout/screen.dart';
import 'package:icanbefitter/features/train/services/finish_pr_lines.dart';
import 'package:icanbefitter/features/train/services/finish_summary.dart';

import '../features/train/log_exercise/card_harness.dart';

final _day = DateTime(2031, 3, 5); // a Wednesday

const FinishPrRecord _bench = (
  name: 'Bench Press',
  text: '82.5 kg',
  earlierText: '80 kg',
  isReps: false,
);
const FinishPrRecord _pushUp = (
  name: 'Push Up',
  text: '22 reps',
  earlierText: '18 reps',
  isReps: true,
);

class _Week extends CalendarWeekNotifier {
  _Week(this.cells);
  final List<CalendarDayData> cells;
  @override
  List<CalendarDayData> build() => cells;
}

List<CalendarDayData> _week({
  CalendarDayStatus wednesday = CalendarDayStatus.completed,
  DateTime? monday,
}) {
  final start = monday ?? DateTime(2031, 3, 3);
  const statuses = [
    CalendarDayStatus.completed,
    CalendarDayStatus.rest,
    CalendarDayStatus.completed,
    CalendarDayStatus.rest,
    CalendarDayStatus.planned,
    CalendarDayStatus.rest,
    CalendarDayStatus.rest,
  ];
  return [
    for (var i = 0; i < 7; i++)
      CalendarDayData(
        date: DateTime(start.year, start.month, start.day + i),
        dayName: 'MTWTFSS'[i],
        status: i == 2 ? wednesday : statuses[i],
        isToday: i == 2,
      ),
  ];
}

FinishSummary _summary({
  List<FinishPrRecord> records = const [],
  double volumeKg = 4200,
  int reps = 90,
  int seconds = 0,
  DateTime? day,
  bool firstWorkout = false,
  FourWeeks? fourWeeks,
}) =>
    FinishSummary(
      sessionDate: day ?? _day,
      sets: 37,
      time: '46:12',
      volumeKg: volumeKg,
      reps: reps,
      seconds: seconds,
      records: records,
      firstWorkout: firstWorkout,
      fourWeeks: fourWeeks,
    );

Future<void> scrollListTo(WidgetTester tester, Finder target) async {
  final list = tester.widget<ListView>(find.byType(ListView)).controller!;
  for (var i = 0; i < 20 && target.evaluate().isEmpty; i++) {
    list.jumpTo(list.position.maxScrollExtent);
    await tester.pump();
  }
  await tester.ensureVisible(target);
  await tester.pump();
}

Future<ScreenHarness> _finished(
  WidgetTester tester, {
  FinishSummary? summary,
  List<CalendarDayData>? week,
  String? fullName = 'Rahul Sharma',
  DateTime? planDay,
  FinishRankRow? rank,
}) async {
  await ensureHive(tester);
  await tester.runAsync(() => HiveService.instance.userBox.put('profile', {
        'full_name': ?fullName,
      }));
  final s = summary ?? _summary();
  return pumpScreen(
    tester,
    exercises: [exercise(name: 'Bench Press')],
    overrides: [
      calendarWeekProvider.overrideWith(() => _Week(week ?? _week())),
      finishRankProvider.overrideWithValue(rank),
    ],
    // The live state holds two ticked sets: the boxes must not read it.
    seed: (base) => base.copyWith(
      workoutDay: planDay == null
          ? null
          : WorkoutDayData(
              dayNumber: 1,
              name: 'Flip Day',
              date: planDay,
              exercises: base.exercises),
      isComplete: true,
      isSaved: true,
      checkedSets: const {'0-0': true, '0-1': true},
      elapsedSeconds: 61,
      detectedPRs: s.records.map(finishPrLineOf).toList(),
      finishSummary: s,
    ),
  );
}

void main() {
  group('weekTrainingCounts', () {
    test('done and planned; rest and none count in neither', () {
      expect(
        weekTrainingCounts(const [
          CalendarDayStatus.completed,
          CalendarDayStatus.missed,
          CalendarDayStatus.planned,
          CalendarDayStatus.rest,
          CalendarDayStatus.none,
        ]),
        (done: 1, planned: 3),
      );
    });
  });

  group('headline', () {
    testWidgets('one record is shown large with what it beat', (tester) async {
      await _finished(tester, summary: _summary(records: const [_bench]));
      expect(find.text('NEW PERSONAL RECORD'), findsOneWidget);
      expect(find.text('82.5 kg'), findsOneWidget);
      expect(find.text('Bench Press'), findsOneWidget);
      expect(find.text('Up from 80 kg'), findsOneWidget);
      expect(find.textContaining('is done.'), findsNothing);
      await unmountScreen(tester);
    });

    testWidgets('a reps record says in one set', (tester) async {
      await _finished(tester, summary: _summary(records: const [_pushUp]));
      expect(find.text('Up from 18 reps in one set'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('two records: the count and every line', (tester) async {
      await _finished(tester,
          summary: _summary(records: const [_bench, _pushUp]));
      expect(find.text('2 NEW PERSONAL RECORDS'), findsOneWidget);
      expect(find.text('Bench Press: 82.5 kg (was 80 kg)'), findsOneWidget);
      expect(find.text('Push Up: 22 reps (was 18 reps)'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('no record: the day, the count and the week strip',
        (tester) async {
      await _finished(tester);
      expect(find.text('WORKOUT COMPLETE'), findsOneWidget);
      expect(find.text('Flip Day is done.'), findsOneWidget);
      expect(find.text('That is 2 of 3 this week, Rahul.'), findsOneWidget);
      expect(find.byType(WeeklyCalendar), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('a day saved on another week has no week block',
        (tester) async {
      await _finished(tester, week: _week(monday: DateTime(2031, 3, 10)));
      expect(find.text('Flip Day is done.'), findsOneWidget);
      expect(find.textContaining('this week'), findsNothing);
      expect(find.byType(WeeklyCalendar), findsNothing);
      await unmountScreen(tester);
    });

    testWidgets('a day that could not be marked done has no week block',
        (tester) async {
      await _finished(tester,
          week: _week(wednesday: CalendarDayStatus.planned));
      expect(find.textContaining('this week'), findsNothing);
      expect(find.byType(WeeklyCalendar), findsNothing);
      await unmountScreen(tester);
    });

    testWidgets("the placeholder name 'User' is not used", (tester) async {
      await _finished(tester, fullName: 'User');
      expect(find.text('That is 2 of 3 this week.'), findsOneWidget);
      await unmountScreen(tester);
    });
  });

  group('the three boxes', () {
    testWidgets('saved sets and time, kilos in tonnes', (tester) async {
      await _finished(tester);
      expect(find.text('37'), findsOneWidget);
      expect(find.text('46:12'), findsOneWidget);
      expect(find.text('4.2 t'), findsOneWidget);
      expect(find.text('LIFTED'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('no kilos: total reps', (tester) async {
      await _finished(tester, summary: _summary(volumeKg: 0, reps: 36));
      expect(find.text('36'), findsOneWidget);
      expect(find.text('REPS'), findsOneWidget);
      expect(find.text('LIFTED'), findsNothing);
      await unmountScreen(tester);
    });

    testWidgets('time only: two boxes', (tester) async {
      await _finished(tester,
          summary: _summary(volumeKg: 0, reps: 0, seconds: 90));
      expect(find.text('TIME'), findsOneWidget);
      expect(find.text('REPS'), findsNothing);
      expect(find.text('LIFTED'), findsNothing);
      await unmountScreen(tester);
    });
  });

  group('earned moments', () {
    double dy(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

    testWidgets('the first workout: the medal above the records',
        (tester) async {
      await _finished(tester,
          summary: _summary(firstWorkout: true, records: const [_bench]));
      expect(find.byType(FinishMedal), findsOneWidget);
      expect(find.text('BADGE EARNED'), findsOneWidget);
      expect(find.text('You committed, Rahul. Then you showed up.'),
          findsOneWidget);
      expect(dy(tester, 'BADGE EARNED'),
          lessThan(dy(tester, '1 NEW PERSONAL RECORD')));
      expect(find.textContaining('is done.'), findsNothing);
      await unmountScreen(tester);
    });

    testWidgets('four weeks: the count, the cells, the records below',
        (tester) async {
      await _finished(tester,
          summary: _summary(records: const [
            _bench
          ], fourWeeks: (
            done: 12,
            planned: 12,
            weekDone: const [true, true, true, true],
          )));
      expect(find.text('Four weeks done.'), findsOneWidget);
      expect(find.text('12 of 12 workouts, Rahul. That is a habit now.'),
          findsOneWidget);
      expect(find.text('WEEK 4'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsNWidgets(4));
      expect(dy(tester, 'Four weeks done.'),
          lessThan(dy(tester, '1 NEW PERSONAL RECORD')));
      await unmountScreen(tester);
    });

    testWidgets('short of the plan: no habit sentence, an empty week unticked',
        (tester) async {
      await _finished(tester,
          summary: _summary(fourWeeks: (
            done: 7,
            planned: 12,
            weekDone: const [true, false, true, true],
          )));
      expect(find.text('7 of 12 workouts, Rahul.'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsNWidgets(3));
      await unmountScreen(tester);
    });

    testWidgets('the medal vibrates once and is still after REVIEW',
        (tester) async {
      var buzzes = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') buzzes++;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final h =
          await _finished(tester, summary: _summary(firstWorkout: true));
      await tester.pumpAndSettle();
      expect(buzzes, 1);
      h.notifier.reopenWorkout();
      await tester.pump();
      await h.notifier.completeWorkout();
      await tester.pump();
      expect(find.byType(FinishMedal), findsOneWidget);
      expect(
          tester
              .widget<FadeTransition>(find.descendant(
                  of: find.byType(FinishMedal),
                  matching: find.byType(FadeTransition)))
              .opacity
              .value,
          1,
          reason: 'already landed: it does not land again');
      expect(buzzes, 1);
      await unmountScreen(tester);
    });

    testWidgets('with animations off the medal is there at once',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _finished(tester, summary: _summary(firstWorkout: true));
      expect(
          tester
              .widget<FadeTransition>(find.descendant(
                  of: find.byType(FinishMedal),
                  matching: find.byType(FadeTransition)))
              .opacity
              .value,
          1);
      await unmountScreen(tester);
    });

    testWidgets('the rank row shows what it is given, and only then',
        (tester) async {
      await _finished(tester, rank: (
        title: 'Seaman 1st Class',
        have: 3,
        need: 7,
        line: '4 more streak days and you are promoted.',
      ));
      expect(find.text('SEAMAN 1ST CLASS'), findsOneWidget);
      expect(find.text('3 of 7'), findsOneWidget);
      expect(find.text('4 more streak days and you are promoted.'),
          findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('large text: medal and four weeks do not overflow',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _finished(tester,
          summary: _summary(firstWorkout: true, records: const [_bench]));
      expect(tester.takeException(), isNull);
      await _finished(tester,
          summary: _summary(fourWeeks: (
            done: 12,
            planned: 12,
            weekDone: const [true, true, true, true],
          )), rank: (
        title: 'Seaman 1st Class',
        have: 3,
        need: 7,
        line: '4 more streak days and you are promoted.',
      ));
      expect(tester.takeException(), isNull);
      await unmountScreen(tester);
    });
  });

  testWidgets('REVIEW WORKOUT returns to the workout', (tester) async {
    final h = await _finished(tester);
    await tester.ensureVisible(find.text('REVIEW WORKOUT'));
    await tester.tap(find.text('REVIEW WORKOUT'));
    await tester.pump();
    expect(h.state.isComplete, isFalse);
    expect(h.state.finishSummary, isNotNull);
    await unmountScreen(tester);
  });

  testWidgets('a missed day done today shares today, not the plan day',
      (tester) async {
    final planDay = DateTime(2031, 3, 3);
    await ensureHive(tester);
    await tester.runAsync(() async {
      for (final (day, name) in [
        ('2031-03-03', 'Old Plan Move'),
        ('2031-03-05', 'Todays Move'),
      ]) {
        final key = 'exlog_${day}_x';
        final box = HiveService.instance.workoutBox;
        await box.put(key, {
          'exercise_name': name,
          'date': day,
          'logging_type': 'weight_reps',
          'sets': [
            {'weight_kg': 40.0, 'reps': 5},
          ],
        });
        await box.put('exercise_log_index_$day', [key]);
      }
    });
    await _finished(tester, planDay: planDay);
    await tester.ensureVisible(find.text('SHARE YOUR SESSION'));
    await tester.tap(find.text('SHARE YOUR SESSION'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('TODAYS MOVE'), findsOneWidget);
    expect(find.text('OLD PLAN MOVE'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('from review, the saved button returns to the finish screen',
      (tester) async {
    final h = await _finished(tester);
    h.notifier.reopenWorkout();
    await tester.pump();
    final back = find.text('✓ SAVED · SEE SUMMARY');
    await scrollListTo(tester, back);
    await tester.tap(back);
    await tester.pump();
    expect(h.state.isComplete, isTrue);
    expect(find.text('BACK TO HOME'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('large text on a small phone scrolls, nothing overflows',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _finished(tester);
    expect(tester.takeException(), isNull);
    await _finished(tester,
        summary: _summary(records: const [_bench, _pushUp]));
    expect(tester.takeException(), isNull);
    await unmountScreen(tester);
  });

  testWidgets('a promotion earned in the workout opens as BACK TO HOME lands on Home',
      (tester) async {
    final h = await _finished(tester);
    final router = GoRouter(
      initialLocation: '/train/active-workout',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => Scaffold(
            body: shell,
            bottomNavigationBar: TextButton(
              onPressed: () => shell.goBranch(1),
              child: const Text('TRAIN TAB'),
            ),
          ),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                  path: '/home',
                  builder: (_, _) => const PendingPromotionGate(
                      child: Text('HOME SCREEN'))),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/train',
                builder: (_, _) => const Text('TRAIN ROOT'),
                routes: [
                  GoRoute(
                      path: 'active-workout',
                      builder: (_, _) => const ActiveWorkoutScreen()),
                ],
              ),
            ]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump();
    // Home was built once before, as in the app.
    await tester.runAsync(() async {
      router.go('/home');
      await tester.pump();
      router.go('/train/active-workout');
      await tester.pump();
      await UserRepository.instance
          .setPendingPromotionRankCode(kRankLadder[1].code);
      await tester.pump();
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    await tester.ensureVisible(find.text('BACK TO HOME'));
    await tester.runAsync(() async {
      await tester.tap(find.text('BACK TO HOME'));
      for (var n = 0; n < 6; n++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('BACK TO HOME lands on Home and leaves the Train tab at its root',
      (tester) async {
    final h = await _finished(tester);
    final router = GoRouter(
      initialLocation: '/train/active-workout',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => Scaffold(
            body: shell,
            bottomNavigationBar: TextButton(
              onPressed: () => shell.goBranch(1),
              child: const Text('TRAIN TAB'),
            ),
          ),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                  path: '/home',
                  builder: (_, _) => const Text('HOME SCREEN')),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/train',
                builder: (_, _) => const Text('TRAIN ROOT'),
                routes: [
                  GoRoute(
                      path: 'active-workout',
                      builder: (_, _) => const ActiveWorkoutScreen()),
                ],
              ),
            ]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump();
    await tester.ensureVisible(find.text('BACK TO HOME'));
    await tester.tap(find.text('BACK TO HOME'));
    await tester.pumpAndSettle();
    expect(find.text('HOME SCREEN'), findsOneWidget);
    await tester.tap(find.text('TRAIN TAB'));
    await tester.pumpAndSettle();
    expect(find.text('TRAIN ROOT'), findsOneWidget);
    await unmountScreen(tester);
  });
}
