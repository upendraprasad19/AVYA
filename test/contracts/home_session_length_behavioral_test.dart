// O14 of the web check: Home asks for the workout length in its own card. From
// the tap to the profile and the plan, over the real generator, library and
// Hive. Plan docs/plans/web-check-coach-food-home.md, D.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/profile_nudge_card.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final library =
      (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
              as List)
          .cast<Map>();

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    // A Monday.
    setTestClockTo(DateTime.parse('2031-06-09T09:00:00+05:30'));
    await HiveService.instance.exerciseBox.putAll({
      for (final r in library) '${r['id']}': Map<String, dynamic>.from(r),
    });
  });
  tearDown(() async {
    resetTestClock();
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  Map<dynamic, dynamic> profile() =>
      HiveService.instance.userBox.get('profile') as Map;
  Future<void> store([Map<String, dynamic> more = const {}]) =>
      HiveService.instance.userBox.put('profile', {
        'full_name': 'Asha Rao',
        'date_of_birth': '1999-01-01',
        'gender': 'female',
        'height_cm': 165.0,
        'current_weight_kg': 70.0,
        'primary_goal': 'build_muscle',
        'equipment_access': 'full_gym',
        'days_per_week': 3,
        'fitness_experience': 'intermediate',
        'lifestyle_activity': 'desk_job',
        'physique_focus': 'balanced',
        'injuries': ['none'],
        'target_weight_kg': 72.0,
        'body_fat_percent': 25.0,
        'pace_preference': 'balanced',
        ...more,
      });
  Future<void> plan() =>
      WorkoutScheduleReadService.instance.generateAndSchedule(
          goal: 'build_muscle',
          equipment: 'full_gym',
          daysPerWeek: 3,
          preferredDays: [0, 2, 4],
          startDate: DateTime(2031, 6, 9));
  int sets(String day) => [
        for (final e in (HiveService.instance.workoutBox.get('schedule_$day')
            as Map)['exercises'] as List)
          ((e as Map)['sets'] as num).toInt(),
      ].fold(0, (a, b) => a + b);

  Future<void> frames(WidgetTester t) => t.runAsync(() async {
        await t.pump();
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> tap(WidgetTester t, String key) async {
    await t.runAsync(() async => t.tap(find.byKey(Key(key))));
    await frames(t);
    await frames(t);
  }

  Future<void> pump(WidgetTester t, {double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 700);
    addTearDown(t.view.reset);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: ProfileNudgeCard()))),
      GoRoute(
          path: '/profile/edit',
          builder: (_, _) => const Scaffold(body: Text('THE FORM'))),
    ]);
    addTearDown(router.dispose);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(text)),
                child: child!),
          ),
        )));
    await frames(t);
  }

  testWidgets('30 minutes: asked, rebuilt from today, stored, and the card '
      'goes', (t) async {
    await t.runAsync(() async {
      await store();
      await plan();
    });
    final before = sets('2031-06-09');
    await pump(t);
    expect(find.text('How long is your usual workout?'), findsOneWidget);
    expect(find.byKey(const Key('session_length_90')), findsNothing);
    await tap(t, 'session_length_30');
    expect(find.text('Rebuild your workouts?'), findsOneWidget);
    expect(profile()['session_duration_minutes'], isNull,
        reason: 'nothing is stored before the answer');
    await tap(t, 'session_length_rebuild');
    await frames(t);
    expect(profile()['session_duration_minutes'], 30);
    expect(sets('2031-06-09'), lessThan(before));
    expect(find.text('How long is your usual workout?'), findsNothing);
    expect(find.text('Your workouts from today fit about 30 minutes.'),
        findsOneWidget);
  });

  testWidgets('"Keep my plan" stores the length and leaves the plan',
      (t) async {
    await t.runAsync(() async {
      await store();
      await plan();
    });
    final before = sets('2031-06-09');
    await pump(t);
    await tap(t, 'session_length_30');
    await tap(t, 'session_length_keep_plan');
    expect(profile()['session_duration_minutes'], 30);
    expect(sets('2031-06-09'), before);
  });

  for (final answer in ['session_length_keep_plan', 'session_length_rebuild']) {
    testWidgets('another account by the time of the answer ($answer): '
        'nothing is stored there', (t) async {
      await t.runAsync(() async {
        await store();
        await plan();
      });
      await pump(t);
      await tap(t, 'session_length_30');
      await t.runAsync(() async {
        await HiveUserSession.openForUser('7a1b2c3d-1111-2222-3333-444444444444');
        await store();
        await plan();
      });
      final theirs = sets('2031-06-09');
      await tap(t, answer);
      await frames(t);
      expect(profile()['session_duration_minutes'], isNull);
      expect(sets('2031-06-09'), theirs);
      await t.runAsync(() => HiveUserSession.openForUser(kTestUserId));
    });
  }

  testWidgets('60 is what the plan uses: one tap, no question', (t) async {
    await t.runAsync(() async {
      await store();
      await plan();
    });
    await pump(t);
    await tap(t, 'session_length_60');
    expect(find.text('Rebuild your workouts?'), findsNothing);
    expect(profile()['session_duration_minutes'], 60);
    expect(find.text('Saved: about 60 minutes.'), findsOneWidget);
  });

  testWidgets('"Not now" stores no length and rests; advanced gets 90',
      (t) async {
    await t.runAsync(() => store({'fitness_experience': 'advanced'}));
    await pump(t, text: 2);
    expect(t.takeException(), isNull, reason: 'large text, small phone');
    expect(find.byKey(const Key('session_length_90')), findsOneWidget);
    for (final k in ['session_length_30', 'session_length_not_now']) {
      expect(t.getSize(find.byKey(Key(k))).height, greaterThanOrEqualTo(48));
    }
    await tap(t, 'session_length_not_now');
    expect(find.text('How long is your usual workout?'), findsNothing);
    expect(profile()['session_duration_minutes'], isNull);
    expect(MigratedKey.read<String>('profile_nudge_dismissed_at'), isNotNull);
  });

  testWidgets('another missing field opens the form; its x is 48 wide and '
      'opens nothing', (t) async {
    await t.runAsync(() =>
        store({'session_duration_minutes': 45, 'body_fat_percent': null}));
    await pump(t);
    final x = find.byKey(const Key('profile_nudge_dismiss'));
    expect(t.getSize(x).shortestSide, greaterThanOrEqualTo(48));
    // A near miss of the drawn x is still the x.
    await t.runAsync(() async => t.tapAt(t.getCenter(x) + const Offset(-20, 0)));
    await frames(t);
    expect(find.text('THE FORM'), findsNothing);
    expect(find.textContaining('calorie targets'), findsNothing);

    await t.runAsync(() => MigratedKey.delete('profile_nudge_dismissed_at'));
    await t.pumpWidget(const SizedBox());
    await pump(t);
    await t.tap(find.textContaining('calorie targets'));
    await frames(t);
    expect(find.text('THE FORM'), findsOneWidget);
  });
}
