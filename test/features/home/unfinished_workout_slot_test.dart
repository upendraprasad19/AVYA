// Home's unfinished-workout card, the missed line, and the midnight check that
// ends or brings back a workout (DayRolloverObserver.checkUnfinishedWorkout),
// on real widgets over real Hive.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/unfinished_workout_copy.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/unfinished_workout_slot.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import '../../helpers/hive_test_setup.dart';

DateTime ist(String day, String hhmm) =>
    DateTime.parse('${day}T$hhmm:00+05:30').toLocal();
const fri = '2026-06-05';
const sat = '2026-06-06';

final _day = WorkoutDayData(
  dayNumber: 5,
  name: 'Push',
  date: DateTime(2026, 6, 5),
  exercises: const [
    ExerciseData(name: 'Test Bench', sets: '3', reps: '8'),
    ExerciseData(name: 'Test Row', sets: '3', reps: '8'),
  ],
);

late WidgetRef _ref;
late ProviderContainer _c; // outlives the Home route

class _Host extends ConsumerWidget {
  const _Host();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _ref = ref;
    _c = ProviderScope.containerOf(context);
    return const Scaffold(
        body: SingleChildScrollView(child: UnfinishedWorkoutSlot()));
  }
}

void main() {
  Directory? dir;
  ActiveWorkoutNotifier n() => _c.read(activeWorkoutProvider.notifier);
  ActiveWorkoutData s() => _c.read(activeWorkoutProvider);

  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    // Fonts first, then Hive: a mocked path_provider makes GoogleFonts throw.
    if (dir == null) {
      await t.pumpWidget(MaterialApp(
          home: Column(children: [
        Text('a', style: AppTypography.h2),
        Text('a', style: AppTypography.mono),
        Text('a', style: AppTypography.body),
        Text('a', style: AppTypography.bodySm),
      ])));
      await t.pump();
      dir = await t.runAsync(setUpHiveForTests);
    }
    SyncFlags.serverFreezeSettleOverrideForTests = false;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      child: MaterialApp.router(
        builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
        routerConfig: GoRouter(routes: [
          GoRoute(path: '/', builder: (_, _) => const _Host()),
          GoRoute(
              path: '/train/active-workout',
              builder: (_, _) => const Text('WORKOUT SCREEN')),
        ]),
      ),
    ));
    await t.pump();
  }

  Future<void> train(WidgetTester t, {bool logged = true}) async {
    n().startWorkout(_day);
    if (logged) {
      for (var i = 0; i < 3; i++) {
        n().recordSetValues(0, i, const SetInputValues(weight: 60, reps: 8));
      }
      n().logSets(0, {0, 1, 2});
    }
    await t.pump();
  }

  /// Ends the test: the timers stop and the box is empty again.
  Future<void> end(WidgetTester t) async {
    DayRolloverObserver.instance.dispose();
    n().cancelWorkout();
    UnfinishedWorkoutStore.clearMissed();
    await t.pumpWidget(const SizedBox());
    await t.pump();
    resetTestClock();
    SyncFlags.serverFreezeSettleOverrideForTests = null;
  }

  // Hive stays open: its writes began inside a fake-async zone, so waiting for
  // a close hangs. The isolate ends with the file.

  final card = find.byKey(const ValueKey('unfinished-workout'));

  testWidgets('shown only once a set is logged; RESUME opens the workout',
      (t) async {
    setTestClockTo(ist(fri, '18:00'));
    await pump(t);
    expect(card, findsNothing);
    await train(t, logged: false);
    expect(card, findsNothing);
    n().recordSetValues(0, 0, const SetInputValues(weight: 60, reps: 8));
    n().logSets(0, {0});
    await t.pump();
    expect(find.text('Push · 1 set logged'), findsOneWidget);
    n().recordSetValues(0, 1, const SetInputValues(weight: 60, reps: 8));
    n().logSets(0, {1});
    await t.pump();
    expect(find.text('Push · 2 sets logged'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('unfinished-workout-resume')));
    await t.pumpAndSettle();
    expect(find.text('WORKOUT SCREEN'), findsOneWidget);
    expect(s().hasInProgressSession, isTrue);
    await end(t);
  });

  testWidgets('DISCARD asks first', (t) async {
    setTestClockTo(ist(fri, '18:00'));
    await pump(t);
    await train(t);
    await t.tap(find.byKey(const ValueKey('unfinished-workout-discard')));
    await t.pumpAndSettle();
    await t.tap(find.text('KEEP'));
    await t.pumpAndSettle();
    expect(card, findsOneWidget);
    await t.tap(find.byKey(const ValueKey('unfinished-workout-discard')));
    await t.pumpAndSettle();
    await t.tap(find.text('DISCARD').last);
    await t.pumpAndSettle();
    expect(card, findsNothing);
    expect(UnfinishedWorkoutStore.read(), isNull);
    await end(t);
  });

  testWidgets('no overflow on a narrow phone with large text', (t) async {
    setTestClockTo(ist(fri, '18:00'));
    await pump(t, width: 320, text: 2);
    await train(t);
    expect(card, findsOneWidget);
    expect(t.takeException(), isNull);
    await end(t);
  });

  testWidgets('RESUME belongs to the card of the day it was planned on',
      (t) async {
    setTestClockTo(ist(fri, '23:50'));
    await pump(t);
    expect(s().isSessionOf(DateTime(2026, 6, 5)), isFalse, reason: 'none yet');
    await train(t);
    expect(s().isSessionOf(DateTime(2026, 6, 5)), isTrue);
    expect(s().isSessionOf(DateTime(2026, 6, 6)), isFalse);
    await end(t);
  });

  testWidgets('the check ends a workout by itself three hours after the last set',
      (t) async {
    setTestClockTo(ist(fri, '23:50'));
    await pump(t);
    DayRolloverObserver.instance.init(_ref);
    await train(t);
    setTestClockTo(ist(sat, '00:05'));
    DayRolloverObserver.instance.checkUnfinishedWorkout(_ref);
    await t.pump();
    expect(card, findsOneWidget);

    // A LOG at 00:30 moves the end; the timer set for 02:50 finds it alive.
    setTestClockTo(ist(sat, '00:30'));
    n().recordSetValues(1, 0, const SetInputValues(weight: 40, reps: 8));
    n().logSets(1, {0});
    setTestClockTo(ist(sat, '02:50'));
    await t.pump(const Duration(hours: 2, minutes: 46));
    expect(card, findsOneWidget);

    setTestClockTo(ist(sat, '03:30'));
    await t.pump(const Duration(minutes: 41));
    await t.pump();
    expect(card, findsNothing);
    expect(s().workoutDay, isNull);
    expect(find.text("Yesterday's workout wasn't completed, so it wasn't saved."),
        findsOneWidget);
    await t.tap(find.byKey(const ValueKey('missed-workout-dismiss')));
    await t.pump();
    expect(find.byKey(const ValueKey('missed-workout')), findsNothing);
    expect(UnfinishedWorkoutStore.missedDay(), isNull);
    await end(t);
  });

  testWidgets('a cold start before the end brings it back, paused', (t) async {
    setTestClockTo(ist(fri, '23:50'));
    await pump(t);
    await train(t);
    setTestClockTo(ist(sat, '00:10'));
    await pump(t); // a new ProviderScope: the old session is gone
    DayRolloverObserver.instance.checkUnfinishedWorkout(_ref);
    await t.pump();
    expect(card, findsOneWidget);
    expect(n().isPaused, isTrue);
    await end(t);
  });

  test('the missed line names the day', () {
    expect(missedWorkoutLine(fri, today: sat), startsWith("Yesterday's "));
    expect(missedWorkoutLine(fri, today: '2026-06-08'), startsWith("Friday's "));
    expect(missedWorkoutLine('2026-06-07', today: '2026-06-09'),
        startsWith("Sunday's "));
  });
}
