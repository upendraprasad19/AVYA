// First month, piece 1e (plan
// docs/plans/2026-12-29-first-month-1e-after-week-four.md): the free extra week
// after the fourth, on the finish screen, on Home and in the coach line.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/providers/week_offer_provider.dart';
import 'package:icanbefitter/features/train/services/finish_summary.dart';
import 'package:icanbefitter/features/train/widgets/plan_expired_card.dart';
import 'package:icanbefitter/features/train/widgets/week_offer_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../features/train/log_exercise/card_harness.dart';
import '../helpers/hive_test_setup.dart';

/// Week 4 runs Mon 3 Mar to Sun 9 Mar 2031; the extra week would start on the
/// 10th. Today is Wednesday the 5th.
final _planStart = DateTime(2031, 2, 10);
final _planEnd = DateTime(2031, 3, 9);

String _key(DateTime d) => 'schedule_${istDateStr(d)}';

Map<String, dynamic> _workout(String name, {String status = 'planned'}) => {
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'workout_focus': 'Back',
      'week': 3,
      'phase': 1,
      'exercises': [
        {'exercise_name': 'Row'}
      ],
    };

/// The source (peak) week, and week 4 with only today's finished session.
Map<String, Map<String, dynamic>> _rows() => {
      _key(DateTime(2031, 2, 24)): _workout('Push', status: 'completed'),
      _key(DateTime(2031, 2, 26)): _workout('Pull', status: 'completed'),
      _key(DateTime(2031, 3, 5)): _workout('Legs', status: 'completed'),
    };

Future<void> _seed({
  Map<String, Map<String, dynamic>>? rows,
  DateTime? start,
  DateTime? end,
  bool trained = true,
  String? time,
}) async {
  final box = HiveService.instance.workoutBox;
  await box.clear();
  await HiveService.instance.userBox.clear();
  await box.putAll(rows ?? _rows());
  if (trained) {
    await box.put('wlog_2031-03-05',
        {'type': 'workout_log', 'date': '2031-03-05'});
  }
  await MigratedKey.write(
      'plan_start_date', (start ?? _planStart).toIso8601String());
  await MigratedKey.write('plan_end_date', (end ?? _planEnd).toIso8601String());
  await HiveService.instance.userBox.put('profile', <String, dynamic>{
    'full_name': 'Rahul Sharma',
    'preferred_workout_time': ?time,
  });
}

void _pin(DateTime now) {
  setTestClockTo(now);
  addTearDown(resetTestClock);
  HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
  SyncService.pausedForSimulation = true;
  SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
  addTearDown(() {
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SyncService.pausedForSimulation = false;
  });
}

final _wednesday = DateTime(2031, 3, 5, 9);

class _Pro extends SubscriptionInfoNotifier {
  @override
  SubscriptionInfoData build() => const SubscriptionInfoData(isPro: true);
}

final signedInOverrides = <Override>[
  authUserIdTokenProvider.overrideWithValue(kTestUserId),
];

Future<ProviderContainer> _container(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  final container = ProviderContainer(overrides: [
    ...signedInOverrides,
    ...overrides,
  ]);
  addTearDown(container.dispose);
  return container;
}

Future<ScreenHarness> _finished(WidgetTester tester) async {
  return pumpScreen(
    tester,
    exercises: [exercise(name: 'Row')],
    overrides: [finishRankProvider.overrideWithValue(null)],
    seed: (base) => base.copyWith(
      isComplete: true,
      isSaved: true,
      finishSummary: FinishSummary(
        sessionDate: DateTime(2031, 3, 5),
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

Future<void> _ready(WidgetTester tester, Future<void> Function() seed) async {
  // Hive first: its setup sets the same seams _pin does.
  await ensureHive(tester);
  _pin(_wednesday);
  await tester.runAsync(seed);
}

void main() {
  group('when the extra week is offered', () {
    late Directory dir;
    setUp(() async {
      dir = await setUpHiveForTests();
    });
    tearDown(() async {
      resetTestClock();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      await tearDownHiveForTests(dir);
    });

    DateTime? offer({List<Override> overrides = const []}) {
      final c = ProviderContainer(overrides: [
        ...signedInOverrides,
        ...overrides,
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(weekOfferProvider, (_, _) {});
      addTearDown(sub.close);
      return sub.read();
    }

    Future<void> ready({
      DateTime? now,
      Map<String, Map<String, dynamic>>? rows,
      DateTime? end,
      bool trained = true,
    }) async {
      _pin(now ?? _wednesday);
      await _seed(rows: rows, end: end, trained: trained);
    }

    test('the last week with nothing left: the Monday after it', () async {
      await ready();
      expect(offer(), DateTime(2031, 3, 10));
    });

    test('a later session this week: nothing', () async {
      await ready(rows: {
        ..._rows(),
        _key(DateTime(2031, 3, 7)): _workout('Legs'),
      });
      expect(offer(), isNull);
    });

    test("today's still unfinished: nothing", () async {
      await ready(rows: {_key(DateTime(2031, 3, 5)): _workout('Legs')});
      expect(offer(), isNull);
    });

    test('a day already placed in the target week: nothing', () async {
      await ready(rows: {
        ..._rows(),
        _key(DateTime(2031, 3, 12)): _workout('Mine'),
      });
      expect(offer(), isNull);
    });

    test('PRO, never trained, or the history not back: nothing', () async {
      await ready();
      expect(
          offer(overrides: [subscriptionInfoProvider.overrideWith(_Pro.new)]),
          isNull);
      await ready(trained: false);
      expect(offer(), isNull);
      await ready();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(offer(), isNull);
    });

    test('after the plan ended, or more than six days before: nothing',
        () async {
      await ready(now: DateTime(2031, 3, 10, 9));
      expect(offer(), isNull);
      await ready(end: DateTime(2031, 3, 16), rows: const {});
      expect(offer(), isNull);
      await ready(end: DateTime(2031, 3, 11), rows: const {});
      expect(offer(), isNotNull);
    });

    test('inside a finished hold week (holdWeek would refuse): nothing',
        () async {
      await ready(rows: {
        _key(DateTime(2031, 3, 5)): {
          ..._workout('Push', status: 'completed'),
          'is_hold': true,
          'hold_ordinal': 1,
          'week': 5,
        },
      });
      expect(offer(), isNull);
    });
  });

  testWidgets('the finish screen offers it, books it and says so',
      (tester) async {
    await _ready(tester, _seed);
    final h = await _finished(tester);
    final strip = h.container.listen(calendarWeekProvider, (_, _) {});
    addTearDown(strip.close);
    expect(find.text('WHAT COMES NEXT'), findsOneWidget);
    expect(find.text('One more week, free'), findsOneWidget);
    expect(
        find.text('Your strongest week again at the same weights, from '
            'Monday 10 Mar.'),
        findsOneWidget);
    final filled = tester
        .widgetList<WardButton>(find.byType(WardButton))
        .where((b) => b.variant == WardButtonVariant.primary);
    expect(filled.map((b) => b.label), ['KEEP TRAINING']);

    await tester.ensureVisible(find.text('KEEP TRAINING'));
    await tester.runAsync(() async {
      await tester.tap(find.text('KEEP TRAINING'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(
        (HiveService.instance.workoutBox.get(_key(DateTime(2031, 3, 10)))
            as Map?)?['workout_name'],
        'Push');
    expect(find.text('Your extra week is booked'), findsOneWidget);
    expect(find.text('Push, Monday'), findsOneWidget);
    expect(find.text('BACK TO HOME'), findsWidgets);
    // No time saved: no reminder is promised.
    expect(find.textContaining('remind you'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('the Home card books too, with no Back to Home', (tester) async {
    await _ready(tester, _seed);
    notificationsAllowed = () => true;
    addTearDown(() => notificationsAllowed = phoneAllowsNotifications);
    await tester.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {
        ...?(box.get('profile') as Map?)?.cast<String, dynamic>(),
        'preferred_workout_time': '18:00',
      });
    });
    final container = await _container(tester);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
          home: Scaffold(body: WeekOfferCard(surface: WeekSurface.home))),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('KEEP TRAINING'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(find.text('Your extra week is booked'), findsOneWidget);
    expect(find.text('BACK TO HOME'), findsNothing);
    expect(find.text("I'll remind you at 5:30 PM."), findsOneWidget);
    // Home lives on: the message ends when the week starts, and for PRO.
    expect(container.read(weekBookedShownProvider(WeekSurface.home)), isTrue);
    expect(
        container.read(weekBookedShownProvider(WeekSurface.finish)), isFalse);
    setTestClockTo(DateTime(2031, 3, 10, 7));
    container.invalidate(todayWorkoutProvider);
    await tester.pumpAndSettle();
    expect(find.text('Your extra week is booked'), findsNothing);
    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });

  testWidgets('booked: not shown to somebody who is PRO by now',
      (tester) async {
    await _ready(tester, _seed);
    final container = await _container(tester,
        overrides: [subscriptionInfoProvider.overrideWith(_Pro.new)]);
    container
        .read(weekBookedProvider(WeekSurface.home).notifier)
        .mark(DateTime(2031, 3, 10));
    expect(container.read(weekBookedShownProvider(WeekSurface.home)), isFalse);
    container.dispose();
  });

  testWidgets('the button waits while the week is written', (tester) async {
    await _ready(tester, _seed);
    final container = await _container(tester);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
          home: Scaffold(body: WeekOfferCard(surface: WeekSurface.home))),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('KEEP TRAINING'));
      await tester.pump();
      expect(
          tester.widget<WardButton>(find.byType(WardButton)).onPressed, isNull);
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });

  testWidgets('the coach line: four weeks done', (tester) async {
    for (final (now, line) in [
      (_wednesday, 'Four weeks done. Your free extra week is below.'),
      (
        DateTime(2031, 3, 8, 9),
        'Four weeks done. Rest this weekend. Your free extra week is below.'
      ),
    ]) {
      await _ready(tester, _seed);
      setTestClockTo(now);
      final container = await _container(tester);
      expect(container.read(aiInsightProvider), line);
      container.dispose();
    }
  });

  testWidgets('the coach line: the next session and the saved time',
      (tester) async {
    final rows = {
      ..._rows(),
      _key(DateTime(2031, 3, 6)): _workout('Pull'),
    };
    await _ready(tester, () => _seed(rows: rows));
    final container = await _container(tester);
    final sub = container.listen(aiInsightProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read(), 'Pull is next, tomorrow.');
    await tester.runAsync(() => HiveService.instance.userBox
        .put('profile', {'preferred_workout_time': '18:30'}));
    container.invalidate(userProfileProvider);
    expect(sub.read(), 'Pull is next, tomorrow at 6:30 PM.');
    container.dispose();
  });

  testWidgets('expired card: the free week leads while PRO is not sold',
      (tester) async {
    await _ready(tester, _seed);
    addTearDown(() => PurchaseMode.debugOverrideForTests = null);
    Future<void> pump(PurchaseMode mode) async {
      PurchaseMode.debugOverrideForTests = mode;
      await tester.pumpWidget(ProviderScope(
        overrides: signedInOverrides,
        child: MaterialApp(
            home: Scaffold(body: PlanExpiredCard(key: ValueKey(mode)))),
      ));
      await tester.pump();
    }

    double top(Finder f) => tester.getTopLeft(f).dy;
    final hold = find.text('Hold the line — another week');
    final deploy = find.textContaining('Deploy to Phase');
    await pump(PurchaseMode.none);
    expect(top(hold), lessThan(top(deploy)));
    expect(find.text('Hold the line for one more free week.'), findsOneWidget);
    await pump(PurchaseMode.razorpay);
    expect(top(deploy), lessThan(top(hold)));
    expect(find.text('Hold the line for one more free week.'), findsNothing);
    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });

  testWidgets('no overflow on a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _ready(tester, _seed);
    await _finished(tester);
    await tester.drag(
        find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await unmountScreen(tester);
  });
}
