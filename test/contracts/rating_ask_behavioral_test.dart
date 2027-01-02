// The store rating request (plan docs/plans/2026-12-30-ai-stops-after-week-four.md,
// unit A): when it is due, and that it comes on Home after a finished workout only.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rating_ask.dart';
import 'package:icanbefitter/core/services/user_config_migrator.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/rating_ask_gate.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

final _monday = DateTime(2031, 3, 3);

RatingAskKind? _due({
  int days = 9,
  int phase = 1,
  DateTime? start,
  bool noPlan = false,
  DateTime? aiEnds,
  required DateTime today,
  String? first = '2031-03-08',
  String? second,
}) =>
    ratingAskDue(
      workoutDays: days,
      phase: phase,
      planStart: noPlan ? null : start ?? _monday,
      aiEndsAt: aiEnds,
      today: today,
      firstAskedOn: first,
      secondAskedOn: second,
    );

DateTime _day(int n) => DateTime(2031, 3, 3 + n, 19, 30);

class _SeededNotifier extends ActiveWorkoutNotifier {
  _SeededNotifier(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

/// Saves one push-up set on [day] through the FINISH path.
Future<void> _finish(DateTime day) async {
  const ex = ExerciseData(
      name: 'Push Up', sets: '1', loggingType: 'bodyweight_reps');
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWithValue('u'),
    activeWorkoutProvider.overrideWith(() => _SeededNotifier(ActiveWorkoutData(
          workoutDay: WorkoutDayData(
              dayNumber: 1, name: 'Push', date: day, exercises: const [ex]),
          exercises: const [ex],
          checkedSets: const {'0-0': true},
          setInputValues: const {'0-0': SetInputValues(reps: 10)},
        ))),
  ]);
  addTearDown(c.dispose);
  await c.read(activeWorkoutProvider.notifier).completeWorkout();
}

void main() {
  group('the rule', () {
    test('first: from the third workout day, once', () {
      expect(_due(days: 2, first: null, today: _day(3)), isNull);
      expect(_due(days: 3, first: null, today: _day(4)), RatingAskKind.third);
      expect(_due(days: 40, first: null, today: _day(90)), RatingAskKind.third);
      expect(_due(days: 4, today: _day(6)), isNull);
    });

    test('second: Monday and Tuesday of week four only', () {
      final due = [
        for (var n = 0; n < 35; n++)
          if (_due(today: _day(n)) == RatingAskKind.weekFour) n
      ];
      expect(due, [21, 22]);
    });

    test('second: with an end date its last week counts, not the plan made again',
        () {
      // Monday 31 March, 00:00 in India: four weeks after _monday.
      final ends = DateTime.utc(2031, 3, 30, 18, 30);
      for (final start in [DateTime(2031, 3, 17), null]) {
        final due = [
          for (var n = 0; n < 45; n++)
            if (_due(
                    today: _day(n),
                    start: start,
                    noPlan: start == null,
                    aiEnds: ends) ==
                RatingAskKind.weekFour)
              n
        ];
        expect(due, [21, 22]);
      }
      expect(_due(today: _day(21), phase: 2, aiEnds: ends), isNull);
    });

    test('second: the day is India\'s, whatever the zone of the clock', () {
      // Sunday 18:29 and 18:30 UTC: 23:59 and 00:00 in India.
      expect(_due(today: DateTime.utc(2031, 3, 23, 18, 29)), isNull);
      expect(_due(today: DateTime.utc(2031, 3, 23, 18, 30)),
          RatingAskKind.weekFour);
    });

    test('second: not twice, not on the first ask\'s day, not later phases', () {
      expect(_due(today: _day(21), second: '2031-03-24'), isNull);
      expect(_due(today: _day(21), first: '2031-03-24'), isNull);
      expect(_due(today: _day(21), phase: 2), isNull);
      expect(_due(today: _day(21), noPlan: true), isNull);
    });
  });

  group('on Home', () {
    late Directory dir;
    late int asked;
    late bool shown;

    setUp(() async {
      dir = await setUpHiveForTests();
      asked = 0;
      shown = true;
      RatingAsk.instance.reset();
      RatingAsk.onWeb = false;
      RatingAsk.request = () async {
        asked++;
        return shown;
      };
      for (var i = 1; i <= 3; i++) {
        await HiveService.instance.workoutBox.put('wlog_2031-03-0$i',
            {'type': 'workout_log', 'date': '2031-03-0$i'});
      }
    });
    tearDown(() async {
      resetTestClock();
      RatingAsk.instance.reset();
      await tearDownHiveForTests(dir);
    });

    String? first() => MigratedKey.read<String>(RatingAsk.firstKey);

    Future<GoRouter> app(WidgetTester tester, String at) async {
      final router = GoRouter(initialLocation: at, routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => Scaffold(body: shell),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                  path: '/home',
                  builder: (_, _) => const RatingAskGate(child: Text('HOME'))),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/train', builder: (_, _) => const Text('TRAIN')),
            ]),
          ],
        ),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      return router;
    }

    Future<void> pass(WidgetTester tester, Duration d) async {
      await tester.pump(d);
      await tester.pump();
    }

    Future<void> leaveFor(
        WidgetTester tester, GoRouter router, String path) async {
      router.go(path);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('comes on Home after a finished workout, and once for it',
        (tester) async {
      // No stamp here: its disk write would never end on the test clock.
      shown = false;
      final router = await app(tester, '/home');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 0, reason: 'opening Home is no finished workout');

      await leaveFor(tester, router, '/train');
      RatingAsk.instance.workoutFinished();
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 0, reason: 'Home is behind another tab');

      await leaveFor(tester, router, '/home');
      expect(asked, 0, reason: 'Home is seen first');

      await leaveFor(tester, router, '/train');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 0, reason: 'left Home before the pause was over');
      await leaveFor(tester, router, '/home');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 1);

      await leaveFor(tester, router, '/train');
      await leaveFor(tester, router, '/home');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('waits for a window of the app that lies over Home',
        (tester) async {
      shown = false;
      final router = await app(tester, '/train');
      RatingAsk.instance.workoutFinished();
      await leaveFor(tester, router, '/home');
      unawaited(showDialog<void>(
          context: tester.element(find.text('HOME')),
          builder: (_) => const Text('WINDOW')));
      await pass(tester, const Duration(seconds: 3));
      await pass(tester, const Duration(seconds: 3));
      expect(find.text('WINDOW'), findsOneWidget);
      expect(asked, 0);
      Navigator.of(tester.element(find.text('WINDOW'))).pop();
      await pass(tester, const Duration(seconds: 1));
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('waits while the app is in the background', (tester) async {
      shown = false;
      final router = await app(tester, '/train');
      RatingAsk.instance.workoutFinished();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await leaveFor(tester, router, '/home');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 1);
      await tester.pumpWidget(const SizedBox());
    });

    // The gate that opens the promotion is left out: its own disk write would
    // never end on the test clock. The stamp is what the rating request reads.
    testWidgets('a promotion has the moment to itself', (tester) async {
      final router = await app(tester, '/train');
      RatingAsk.instance.workoutFinished();
      await tester.runAsync(() => UserRepository.instance
          .setPendingPromotionRankCode(kRankLadder[1].code));
      await leaveFor(tester, router, '/home');
      expect(RatingAsk.instance.waiting, isFalse,
          reason: 'at once: it can be closed within the pause');
      await pass(tester, const Duration(seconds: 3));
      expect(asked, 0);
      await tester.pumpWidget(const SizedBox());
    });

    test('not after the PRO sheet, not on the web, not for another account',
        () async {
      RatingAsk.instance
        ..paywallShown()
        ..workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 0);

      RatingAsk.instance.reset();
      RatingAsk.request = () async => ++asked > 0;
      RatingAsk.onWeb = true;
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 0);

      RatingAsk.onWeb = false;
      RatingAsk.instance.workoutFinished();
      await HiveUserSession.openForUser('6f0a13b2-aaaa-bbbb-cccc-dddddddddddd');
      expect(RatingAsk.instance.waiting, isFalse);
    });

    test('a device without the box is asked again after the next workout',
        () async {
      shown = false;
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 1);
      expect(first(), isNull);
      shown = true;
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(first(), isNotNull);
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 2, reason: 'remembered: not asked a third time');
    });

    test('week four stamps the second day, the first stays', () async {
      setTestClockTo(DateTime(2031, 3, 24, 19));
      await MigratedKey.write(RatingAsk.firstKey, '2031-03-08');
      await MigratedKey.write('plan_start_date', '2031-03-03');
      expect(WorkoutScheduleReadService.instance.getPlanStartDate(), _monday);
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 1);
      expect(first(), '2031-03-08');
      expect(MigratedKey.read<String>(RatingAsk.secondKey), '2031-03-24');
    });

    test('week four of a plan made again: the phone\'s end date is used', () async {
      setTestClockTo(DateTime(2031, 3, 24, 19));
      await MigratedKey.write(RatingAsk.firstKey, '2031-03-08');
      await MigratedKey.write('plan_start_date', '2031-03-17');
      await MigratedKey.write(
          FreeAiWindow.endsAtKey, '2031-03-30T18:30:00.000Z');
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 1);
    });

    test('a finished workout asks on its own day only', () {
      setTestClockTo(DateTime(2031, 3, 3, 19));
      RatingAsk.instance.workoutFinished();
      expect(RatingAsk.instance.waiting, isTrue);
      setTestClockTo(DateTime(2031, 3, 4, 7));
      expect(RatingAsk.instance.waiting, isFalse);
    });

    test('the PRO sheet of another account or day stops nothing', () async {
      setTestClockTo(DateTime(2031, 3, 3, 19));
      RatingAsk.instance.paywallShown();
      setTestClockTo(DateTime(2031, 3, 4, 19));
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(asked, 1);
    });

    test('a store that fails, or an account changed meanwhile: no stamp',
        () async {
      RatingAsk.request = () => throw StateError('no activity');
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(first(), isNull);

      const other = '6f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
      RatingAsk.request = () async {
        await HiveUserSession.openForUser(other);
        return true;
      };
      RatingAsk.instance.workoutFinished();
      await RatingAsk.instance.askIfDue();
      expect(HiveUserSession.currentOwnerFullId, other);
      expect(first(), isNull);
    });

    test('FINISH marks the workout, saving a done day again does not',
        () async {
      setTestClockTo(DateTime(2031, 3, 5, 19));
      await HiveService.instance.workoutBox.put('sched_2031-03-05', {
        'date': '2031-03-05',
        'is_workout_day': true,
        'status': 'scheduled',
        'workout_name': 'Push',
        'exercises': [
          {'name': 'Push Up', 'sets': 1, 'logging_type': 'bodyweight_reps'}
        ],
      });
      await _finish(DateTime(2031, 3, 5));
      expect(RatingAsk.instance.waiting, isTrue);
      RatingAsk.instance.skip();
      await _finish(DateTime(2031, 3, 5));
      expect(RatingAsk.instance.waiting, isFalse);
    });

    test('both stamps belong to the account', () {
      expect(UserConfigMigrator.userScopedKeys,
          containsAll([RatingAsk.firstKey, RatingAsk.secondKey]));
    });
  });

  // Presence only: Home and the sheets need the whole app to run.
  test('the hooks are in place', () {
    String src(String p) => File(p).readAsStringSync();
    expect(src('lib/features/home/screens/home_screen.dart'),
        contains('child: RatingAskGate('));
    for (final p in ['paywall_sheet', 'paywall_sheet_phase_variant']) {
      expect(src('lib/shared/widgets/$p.dart'),
          contains('RatingAsk.instance.paywallShown();'));
    }
  });
}
