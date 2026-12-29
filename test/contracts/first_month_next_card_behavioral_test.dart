// First month, piece 1d (plan
// docs/plans/2026-12-29-first-month-1d-next-card.md): the finish screen's
// next-workout card.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/screens/active_workout/screen.dart';
import 'package:icanbefitter/features/train/services/finish_summary.dart';
import 'package:icanbefitter/core/utils/workout_times.dart';
import 'package:icanbefitter/features/train/services/next_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../features/train/log_exercise/card_harness.dart';

final _today = DateTime(2031, 3, 5); // a Wednesday

String _key(int inDays) =>
    'schedule_${istDateStr(DateTime(2031, 3, 5 + inDays))}';

Map<String, dynamic> _row(String name,
        {String status = 'planned', String focus = 'Back and biceps'}) =>
    {
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'workout_focus': focus,
    };

Future<ScreenHarness> _finished(
  WidgetTester tester, {
  required Map<String, Map<String, dynamic>> rows,
  String? time,
}) async {
  setTestClockTo(DateTime(2031, 3, 5, 9));
  addTearDown(resetTestClock);
  await ensureHive(tester);
  await tester.runAsync(() async {
    await HiveService.instance.workoutBox.clear();
    await HiveService.instance.workoutBox.putAll(rows);
    await HiveService.instance.userBox.put('profile', <String, dynamic>{
      'full_name': 'Rahul Sharma',
      'preferred_workout_time': ?time,
    });
  });
  return pumpScreen(
    tester,
    exercises: [exercise(name: 'Bench Press')],
    overrides: [finishRankProvider.overrideWithValue(null)],
    seed: (base) => base.copyWith(
      isComplete: true,
      isSaved: true,
      finishSummary: FinishSummary(
        sessionDate: _today,
        sets: 12,
        time: '40:00',
        volumeKg: 1000,
        reps: 90,
        seconds: 0,
        records: const [],
        firstWorkout: false,
      ),
    ),
  );
}

Map<String, Map<String, dynamic>> _tomorrow() => {
      _key(0): _row('Push', status: 'completed'),
      _key(1): _row('Pull'),
    };

Future<GoRouter> _routed(WidgetTester tester, ScreenHarness h) async {
  final router = GoRouter(
    initialLocation: '/train/active-workout',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
      GoRoute(
        path: '/train',
        builder: (_, _) => const Scaffold(),
        routes: [
          GoRoute(
              path: 'active-workout',
              builder: (_, _) => const ActiveWorkoutScreen()),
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
  return router;
}

/// Opens the list and taps [label]. The handler starts in the real zone: its
/// save is real Hive I/O, which the fake zone never finishes.
Future<void> _pick(WidgetTester tester, String row, String label) async {
  await tester.ensureVisible(find.text(row));
  await tester.runAsync(() => tester.tap(find.text(row)));
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(find.text(label));
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pumpAndSettle();
}

void main() {
  group('the words and times', () {
    test('76 choices, 4:00 AM to 10:45 PM', () {
      expect(workoutTimeChoices, hasLength(76));
      expect(workoutTimeChoices.first, '04:00');
      expect(workoutTimeChoices.last, '22:45');
    });

    test('a stored time off the quarter marks the nearest, kept in range', () {
      expect(nearestTimeChoice('06:40'), '06:45');
      expect(nearestTimeChoice('06:37'), '06:30');
      expect(nearestTimeChoice('02:00'), '04:00');
      expect(nearestTimeChoice('23:30'), '22:45');
    });

    test('days are calendar days', () {
      expect(daysAhead(_today, DateTime(2031, 3, 6)), 1);
      expect(daysAhead(_today, DateTime(2031, 3, 5, 23)), 0);
      expect(daysAhead(DateTime(2031, 3, 29), DateTime(2031, 4, 2)), 4);
    });

    test('from a week away the date is named', () {
      final next = DateTime(2031, 3, 12);
      expect(nextCardTitle('Pull', next, 7), 'Pull, Wednesday 12 Mar');
      expect(nextCardGoodbye(next, 7), 'See you on Wednesday 12 Mar.');
      expect(nextCardGoodbye(DateTime(2031, 3, 7), 2), 'See you on Friday.');
      expect(nextCardGoodbye(DateTime(2031, 3, 6), 1), 'See you tomorrow.');
      expect(nextCardGoodbye(_today, 0), 'See you later today.');
    });

    test('a reminder is promised only when it can arrive, and never for today', () {
      final friday = DateTime(2031, 3, 7);
      expect(nextCardGoodbye(friday, 2, remindAt: 390),
          "See you on Friday. I'll remind you at 6:30 AM.");
      expect(nextCardGoodbye(friday, 2), 'See you on Friday.');
      expect(nextCardGoodbye(_today, 0, remindAt: 390), 'See you later today.');
      // The day cards hold today and 13 more days.
      expect(reminderPromise(13, 390), isNotNull);
      expect(reminderPromise(14, 390), isNull);
      expect(nextCardGoodbye(friday, 1, remindAt: 1080),
          "See you tomorrow. I'll remind you at 6:00 PM.");
    });
  });

  testWidgets('tomorrow: the card, one gold button, two links', (tester) async {
    await _finished(tester, rows: _tomorrow());
    expect(find.text('NEXT, TOMORROW'), findsOneWidget);
    expect(find.text('Pull, Thursday'), findsOneWidget);
    expect(find.text('Back and biceps'), findsOneWidget);
    expect(find.text('Pick a time'), findsOneWidget);
    expect(find.text("I'LL BE THERE"), findsOneWidget);
    // BACK TO HOME is a link, not a second filled button.
    expect(find.text('BACK TO HOME'), findsOneWidget);
    expect(find.widgetWithText(WardButton, 'BACK TO HOME'), findsNothing);
    final filled = tester
        .widgetList<WardButton>(find.byType(WardButton))
        .where((b) => b.variant == WardButtonVariant.primary);
    expect(filled.map((b) => b.label), ["I'LL BE THERE"]);
    for (final link in ['BACK TO HOME', 'REVIEW WORKOUT']) {
      final tap = find.ancestor(
          of: find.text(link), matching: find.byType(GestureDetector));
      expect(tester.getSize(tap.first).height, greaterThanOrEqualTo(44),
          reason: link);
    }
    await unmountScreen(tester);
  });

  testWidgets('a sick day that keeps its workout is not the next one', (tester) async {
    await _finished(tester, rows: {
      _key(0): {..._row('Push'), 'reason': 'sick'},
      _key(1): {..._row('Pull'), 'reason': 'sick'},
      _key(2): _row('Legs'),
    });
    expect(find.text('Legs, Friday'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('a late saved time opens the list at its end, not past it',
      (tester) async {
    await _finished(tester, rows: _tomorrow(), time: '22:45');
    await tester.ensureVisible(find.text('10:45 PM'));
    await tester.tap(find.text('10:45 PM'));
    // The first frames: a list opened past its end springs back later.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final position = Scrollable.of(
            tester.element(find.text('10:30 PM', skipOffstage: false)))
        .position;
    expect(position.pixels, position.maxScrollExtent);
    await tester.pumpAndSettle();
    await unmountScreen(tester);
  });

  testWidgets('leaving while the time is saved still refreshes the profile',
      (tester) async {
    final h = await _finished(tester, rows: _tomorrow());
    await _routed(tester, h);
    final sub = h.container.listen(userProfileProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.ensureVisible(find.text('Pick a time'));
    await tester.runAsync(() => tester.tap(find.text('Pick a time')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('6:15 AM'));
      await tester.pump(const Duration(milliseconds: 1));
      // Leave before the write returns.
      GoRouter.of(tester.element(find.text("I'LL BE THERE"))).go('/home');
      await tester.pumpAndSettle();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text("I'LL BE THERE"), findsNothing);
    expect(sub.read()['preferred_workout_time'], '06:15');
    await unmountScreen(tester);
  });

  testWidgets('a rest day between is passed over', (tester) async {
    await _finished(tester, rows: {
      _key(0): _row('Push', status: 'completed'),
      _key(1): {'type': 'rest', 'status': 'planned', 'workout_name': 'Rest'},
      _key(3): _row('Legs', focus: ''),
    });
    expect(find.text('NEXT, IN 3 DAYS'), findsOneWidget);
    expect(find.text('Legs, Saturday'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('today still planned is named first', (tester) async {
    await _finished(tester, rows: {
      _key(0): _row('Push'),
      _key(1): _row('Pull'),
    });
    expect(find.text('NEXT, TODAY'), findsOneWidget);
    expect(find.text('Push, Wednesday'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('nothing planned: no card, BACK TO HOME stays the button',
      (tester) async {
    await _finished(tester,
        rows: {_key(0): _row('Push', status: 'completed')});
    expect(find.text("I'LL BE THERE"), findsNothing);
    expect(find.widgetWithText(WardButton, 'BACK TO HOME'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('a picked time is stored as HH:MM and shown', (tester) async {
    await _finished(tester, rows: _tomorrow());
    await _pick(tester, 'Pick a time', '6:15 AM');
    expect(
        (HiveService.instance.userBox.get('profile')
            as Map)['preferred_workout_time'],
        '06:15');
    expect(find.text('6:15 AM'), findsOneWidget);
    expect(find.text('Saved. 6:15 AM is your time for every workout.'),
        findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('a stored time is shown', (tester) async {
    await _finished(tester, rows: _tomorrow(), time: '18:30:00');
    expect(find.text('6:30 PM'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets("I'LL BE THERE leaves for Home with the goodbye at once",
      (tester) async {
    final h = await _finished(tester, rows: _tomorrow());
    final router = await _routed(tester, h);
    // A just-saved line must not hold the goodbye back.
    await _pick(tester, 'Pick a time', '6:15 AM');
    await tester.ensureVisible(find.text("I'LL BE THERE"));
    await tester.tap(find.text("I'LL BE THERE"));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home');
    expect(find.text('See you tomorrow.'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets("I'LL BE THERE promises the reminder of the time just picked",
      (tester) async {
    notificationsAllowed = () => true;
    addTearDown(() => notificationsAllowed = phoneAllowsNotifications);
    final h = await _finished(tester, rows: _tomorrow(), time: '18:00');
    await _routed(tester, h);
    await _pick(tester, '6:00 PM', '6:15 PM');
    await tester.ensureVisible(find.text("I'LL BE THERE"));
    await tester.tap(find.text("I'LL BE THERE"));
    await tester.pumpAndSettle();
    expect(find.text("See you tomorrow. I'll remind you at 5:45 PM."),
        findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('no overflow on a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _finished(tester, rows: _tomorrow(), time: '18:30');
    await tester.drag(
        find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await unmountScreen(tester);
  });
}
