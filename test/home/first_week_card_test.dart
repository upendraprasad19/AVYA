// A new account's first week on Home (first month 4): the questions of the
// first visit, the permission to notify after the time, and the list. Real
// widgets, services and Hive. Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/first_week_provider.dart';
import 'package:icanbefitter/features/home/widgets/first_week_card.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11', sun = '2031-06-15', next = '2031-06-16';

Map<String, dynamic> workout(String date, String name, {String status = 'planned'}) => {
      'date': date,
      'week': 1,
      'phase': 1,
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'exercises': [
        {'exercise_name': 'Row', 'sets': 3}
      ],
      if (status == 'completed') 'completed_at': '${date}T08:00:00',
    };
Map<String, dynamic> rest(String date) => {
      'date': date,
      'week': 1,
      'phase': 1,
      'type': 'rest',
      'status': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
    };

void main() {
  late Directory dir;
  final events = <String>[];
  var allowed = false, allows = true, building = false;
  final store = FirstWeekStore.instance;

  Future<void> put(Map<String, dynamic> row) => HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Map<dynamic, dynamic> row(String day) => HiveService.instance.workoutBox.get('schedule_$day') as Map;
  Object? usual() => (HiveService.instance.userBox.get('profile') as Map)['preferred_workout_time'];
  void clock(String day) => setTestClockTo(DateTime.parse('${day}T10:00:00+05:30'));

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    store.debugReset();
    events.clear();
    allowed = building = false;
    allows = true;
    notificationsAllowed = () => allowed;
    askToNotify = () async {
      events.add('asked, time ${usual()}');
      allowed = allows;
    };
    DaySwapAllowance.debugConsumeForTests = (_) async {
      events.add('free move spent');
      return null;
    };
    SwapService.debugOnPlanPushForTests = () {};
    clock(mon);
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'full_name': 'Asha Rao',
      'onboarding_completed_at': '2031-06-09T04:00:00Z',
    });
    await put(workout(mon, 'Full Body A'));
    await put(rest(tue));
    await put(workout(wed, 'Full Body B'));
    store.begin();
  });
  tearDown(() async {
    notificationsAllowed = phoneAllowsNotifications;
    askToNotify = askPhoneToNotify;
    DaySwapAllowance.debugConsumeForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  Future<void> frames(WidgetTester t, [int n = 3]) => t.runAsync(() async {
        for (var i = 0; i < n; i++) {
          await t.pump(const Duration(milliseconds: 400));
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1400);
    addTearDown(t.view.reset);
    // As in the app: the tabs have a navigator of their own.
    final router = GoRouter(routes: [
      ShellRoute(builder: (_, _, child) => child, routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: SingleChildScrollView(child: FirstWeekCard()))),
        for (final p in ['/train', '/nutrition', '/ai-coach'])
          GoRoute(path: p, builder: (_, _) => Scaffold(body: Text('at $p'))),
      ]),
    ]);
    addTearDown(router.dispose);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          overrides: [phaseBuildRunningProvider.overrideWith((ref) => building)],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
          ),
        )));
    await frames(t);
  }

  Future<void> tap(WidgetTester t, String label) async {
    final exact = find.text(label);
    final f = exact.evaluate().isEmpty ? find.text(label.toUpperCase()) : exact;
    await t.runAsync(() async {
      await t.ensureVisible(f);
      await t.tap(f);
    });
    await frames(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  }

  testWidgets('today is the first workout: the time, then the permission, then what is true', (t) async {
    await pump(t);
    expect(find.text('Your first workout is Full Body A, today. When will you train?'), findsOneWidget);
    expect(events, isEmpty, reason: 'nobody was asked yet');
    await tap(t, 'Remind me');
    expect(usual(), isNull, reason: 'no time picked: the button does nothing');
    await tap(t, '6:00 PM');
    await tap(t, 'Remind me');
    expect(usual(), '18:00');
    expect(events, ['asked, time 18:00']);
    expect(find.text("Set. On workout days I'll remind you at 5:30 PM."), findsOneWidget);
    expect(store.marks.keys, containsAll(['time_asked', 'time_set', 'push_on']));
    expect(find.text('2 OF 5'), findsOneWidget);
    expect(find.text('When will you train?'), findsNothing);
    await end(t);
  });

  testWidgets('sick today with the workout still there: the next one is named, not today', (t) async {
    await t.runAsync(() => put({...workout(mon, 'Full Body A'), 'reason': 'sick'}));
    await pump(t);
    expect(find.textContaining('Full Body A'), findsNothing);
    expect(find.textContaining('Full Body B'), findsOneWidget);
    await end(t);
  });

  testWidgets('the phone says no: the time shows on Home, and nothing is promised', (t) async {
    allows = false;
    await pump(t);
    await tap(t, '7:00 AM');
    await tap(t, 'Remind me');
    expect(find.text("Set. This phone doesn't get my messages, so 7:00 AM shows on your Home instead."), findsOneWidget);
    expect(store.marks.containsKey('push_on'), isFalse);
    expect(store.marks.containsKey('time_set'), isTrue);
    await end(t);
  });

  testWidgets('already allowed: not asked again; a time no reminder reaches promises none', (t) async {
    allowed = true;
    await t.runAsync(() => HiveService.instance.userBox.put(NotificationPrefsRepository.hiveKey, {
          'workout_reminders': {'enabled': false},
        }));
    await pump(t);
    await tap(t, 'Pick a time');
    await tap(t, '6:15 AM');
    expect(find.text('6:15 AM'), findsOneWidget, reason: 'picked, named on the sheet');
    await tap(t, 'Pick a time');
    await t.runAsync(() => t.tapAt(const Offset(10, 10)));
    await frames(t);
    await tap(t, 'Remind me');
    expect(usual(), '06:15');
    expect(events, isEmpty);
    expect(find.textContaining('remind you at'), findsNothing);
    expect(find.text('Set. 6:15 AM shows on your Home.'), findsOneWidget);
    await end(t);
  });

  testWidgets('Later, or closed: not asked again, the row still opens it', (t) async {
    await pump(t);
    await tap(t, 'Later');
    expect(usual(), isNull);
    expect(events, isEmpty);
    expect(store.marks['time_asked'], mon);
    expect(find.text('Later'), findsNothing);
    await t.runAsync(() async => store.mark([FirstWeekMark.coach]));
    await frames(t);
    expect(events, isEmpty, reason: 'at the next start, not on top of "Later"');
    await tap(t, 'Set your workout time');
    expect(find.textContaining('When will you train?'), findsOneWidget);
    await end(t);
  });

  testWidgets('a rest day: start today moves the workout here, without the free move', (t) async {
    clock(tue);
    await t.runAsync(() async {
      await put(rest(mon));
      await HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$tue"}}');
    });
    await pump(t);
    expect(find.text('Your first workout is Full Body B, tomorrow. Want to start today?'), findsOneWidget);
    expect(find.text('KEEP WEDNESDAY'), findsOneWidget);
    await tap(t, 'Start today');
    expect((row(tue)['workout_name'], row(wed)['type']), ('Full Body B', 'rest'));
    expect(events, isEmpty);
    expect(find.textContaining('Could not move'), findsNothing);
    expect(find.text('Your first workout is Full Body B, today. When will you train?'), findsOneWidget);
    await end(t);
  });

  testWidgets('a move that fails says so', (t) async {
    clock(tue);
    await t.runAsync(() async {
      await put(rest(mon));
      await HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$tue"}}');
    });
    SwapService.debugSwapWriteForTests = ({required dateA, required dateB, required build}) => throw StateError('disk');
    addTearDown(() => SwapService.debugSwapWriteForTests = null);
    await pump(t);
    await tap(t, 'Start today');
    expect(find.text('Could not move it. It stays on Wednesday.'), findsOneWidget);
    expect(row(wed)['workout_name'], 'Full Body B');
    await end(t);
  });

  testWidgets('never over something else, nor while a plan is being built', (t) async {
    building = true;
    await pump(t);
    final question = find.textContaining('When will you train?');
    expect(question, findsNothing);
    final home = t.element(find.byType(FirstWeekCard));
    final providers = ProviderScope.containerOf(home);
    unawaited(showDialog<void>(context: home, builder: (_) => const Text('OVER')));
    await frames(t);
    building = false;
    providers.invalidate(phaseBuildRunningProvider);
    await frames(t);
    expect(find.text('OVER'), findsOneWidget);
    expect(question, findsNothing);
    await t.runAsync(() async => Navigator.of(home, rootNavigator: true).pop());
    await frames(t);
    providers.invalidate(firstWeekProvider);
    await frames(t);
    expect(question, findsOneWidget);
    await end(t);
  });

  testWidgets('a rest day kept: nothing moves, the time is next', (t) async {
    clock(tue);
    await t.runAsync(() async {
      await put(rest(mon));
      await HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$tue"}}');
    });
    await pump(t);
    await tap(t, 'Keep Wednesday');
    expect((row(tue)['type'], row(wed)['workout_name']), ('rest', 'Full Body B'));
    expect(find.text('Your first workout is Full Body B, tomorrow. When will you train?'), findsOneWidget);
    await end(t);
  });

  testWidgets('Sunday, the first workout is next week: only the time', (t) async {
    clock(sun);
    await t.runAsync(() async {
      await HiveService.instance.workoutBox.deleteAll(['schedule_$mon', 'schedule_$wed']);
      await put(rest(sun));
      await put(workout(next, 'Full Body A'));
      await HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$sun"}}');
    });
    await pump(t);
    expect(find.text('Your first workout is Full Body A, tomorrow. When will you train?'), findsOneWidget);
    expect(find.text('START TODAY'), findsNothing);
    await end(t);
  });

  testWidgets('an account from before sees nothing; switched off, nobody does', (t) async {
    await t.runAsync(() => HiveService.instance.configBox.put(FirstWeekStore.killSwitch, true));
    await pump(t);
    expect(find.byType(Text), findsNothing);
    await end(t);
    store.debugReset();
    events.clear();
    await t.runAsync(() async {
      await HiveService.instance.configBox.delete(FirstWeekStore.killSwitch);
      await HiveService.instance.workoutBox.delete(FirstWeekStore.key);
    });
    await pump(t);
    expect(find.byType(Text), findsNothing);
    expect(events, isEmpty, reason: 'a young account: the server may know its first week');
    await end(t);
    await t.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {...box.get('profile') as Map, 'onboarding_completed_at': '2031-05-01T04:00:00Z'});
    });
    await pump(t);
    expect(events, ['asked, time null'], reason: 'signed in after the splash screen: Home asks to notify');
    await end(t);
    await pump(t);
    expect(events, hasLength(1));
    await end(t);
  });

  testWidgets('trained before the time was asked: that question is over, a meal stored long ago counts', (t) async {
    await t.runAsync(() async {
      await put(workout(mon, 'Full Body A', status: 'completed'));
      await HiveService.instance.workoutBox.put('wlog_$mon', {'type': 'workout_log', 'date': mon});
      await HiveService.instance.nutritionBox
          .put('0b1f6a52-1c2d-4e3f-8a9b-0c1d2e3f4a5b', {'date': mon, 'meal_type': 'lunch', 'food_name': 'Dal'});
    });
    await pump(t);
    expect(find.text('3 OF 5'), findsOneWidget);
    expect(store.marks.keys, containsAll(['workout', 'meal', 'time_asked']));
    expect(store.marks.keys, isNot(contains('time_set')));
    expect(events, ['asked, time null'], reason: 'nothing to wait for any more');
    await end(t);
  });

  testWidgets('the rows open their screens; what is done is ticked and marked', (t) async {
    store.mark([FirstWeekMark.timeAsked]);
    for (final (label, path) in [
      ('Finish your first workout', '/train'),
      ('Log a meal', '/nutrition'),
      ('Ask the coach', '/ai-coach'),
    ]) {
      await pump(t);
      await tap(t, label);
      expect(find.text('at $path'), findsOneWidget);
      expect(File('lib/core/router/app_router.dart').readAsStringSync(), contains("path: '$path',"));
      await end(t);
    }
    await t.runAsync(() async {
      await put(workout(mon, 'Full Body A', status: 'completed'));
      await HiveService.instance.workoutBox.put('wlog_$mon', {'type': 'workout_log', 'date': mon});
      await HiveService.instance.nutritionBox.put('water_$mon', {'date': mon, 'ml': 250});
    });
    await pump(t);
    expect(find.text('2 OF 5'), findsOneWidget, reason: 'water is no meal');
    expect(store.marks['workout'], mon);
    await end(t);
    await t.runAsync(() async {
      await HiveService.instance.nutritionBox.put('nlog_1', {'date': mon, 'meal_type': 'lunch', 'food_name': 'Dal'});
      final box = HiveService.instance.userBox;
      await box.put('profile', {...box.get('profile') as Map, 'preferred_workout_time': '18:00'});
      store.mark([FirstWeekMark.coach]);
    });
    await pump(t);
    expect(find.text('ALL DONE'), findsOneWidget);
    expect(store.marks['all_done'], mon);
    clock(tue);
    await end(t);
    await pump(t);
    expect(find.byKey(const ValueKey('first-week')), findsNothing);
    await end(t);
  });

  testWidgets('the Today card names the time of an account with a first week', (t) async {
    Future<void> card({double text = 1}) async {
      await t.runAsync(() => t.pumpWidget(ProviderScope(
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
              home: Scaffold(
                body: Consumer(
                  builder: (_, ref, _) => TodayWorkoutCard(
                      usualTime: ref.watch(shownWorkoutTimeProvider),
                      workoutName: 'FULL BODY A',
                      onStart: () {},
                      durationMin: 45,
                      exerciseCount: 6),
                ),
              ),
            ),
          )));
      await frames(t);
    }

    await card();
    expect(find.text('6:00 PM'), findsNothing);
    await end(t);
    await t.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {...box.get('profile') as Map, 'preferred_workout_time': '18:00'});
    });
    await card();
    expect(find.text('6:00 PM'), findsOneWidget);
    await end(t);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(200, 1400); // its share of a 390 px phone
    addTearDown(t.view.reset);
    await card(text: 2);
    expect(find.text('6:00 PM'), findsOneWidget);
    expect(t.takeException(), isNull);
    await end(t);
    t.view.reset();
    await t.runAsync(() => HiveService.instance.workoutBox.delete(FirstWeekStore.key));
    await card();
    expect(find.text('6:00 PM'), findsNothing);
    await end(t);
  });

  testWidgets('a narrow phone with large text', (t) async {
    await pump(t, width: 320, text: 2);
    expect(t.takeException(), isNull);
    await tap(t, 'Later');
    expect(find.byKey(const ValueKey('first-week')), findsOneWidget);
    expect(t.takeException(), isNull);
    await end(t);
  });
}
