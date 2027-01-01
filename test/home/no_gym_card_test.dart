// No gym on Home (first month 3c): from the missed-workout card in, the card
// while it lasts, and the switch for good. Real widgets, services, library,
// generator and Hive. Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_rules.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/missed_question_card.dart';
import 'package:icanbefitter/features/home/widgets/sick_days_card.dart';

import '../helpers/hive_test_setup.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11', thu = '2031-06-12';
void clock(String day, String at) => setTestClockTo(DateTime.parse('${day}T$at:00+05:30'));

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    SickDaysStore.instance.debugReset();
    MissedQuestionStore.instance.debugReset();
    clock(mon, '09:00');
    final box = HiveService.instance.exerciseBox;
    for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map>()) {
      await box.put('${r['id'] ?? r['name']}', Map<String, dynamic>.from(r));
    }
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'full_name': 'Asha Rao',
      'onboarding_completed_at': '2031-05-01T10:00:00Z',
      'preferred_workout_time': '18:00',
      'primary_goal': 'build_muscle',
      'fitness_experience': 'beginner',
      'equipment_access': 'full_gym',
      'equipment_exclusions': ['cable machine'],
      'days_per_week': 3,
      'injuries': ['none'],
    });
    // Monday, Wednesday, Friday.
    await WorkoutScheduleReadService.instance.generateAndSchedule(
        goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 3, preferredDays: [0, 2, 4], startDate: DateTime(2031, 6, 9));
  });
  tearDown(() async {
    resetTestClock();
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  Map<String, dynamic> row(String day) =>
      Map<String, dynamic>.from(HiveService.instance.workoutBox.get('schedule_$day') as Map);
  List<String> gymDays() => [
        for (var i = 0; i < 28; i++)
          if (goesBodyweight(row(DaySwapRules.addDays(mon, i)))) DaySwapRules.addDays(mon, i),
      ];

  Future<void> frames(WidgetTester t) => t.runAsync(() async {
        await t.pump();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await t.pump(const Duration(milliseconds: 400));
      });
  Future<void> pump(WidgetTester t, {double width = 390, double text = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1800);
    addTearDown(t.view.reset);
    await t.runAsync(() => t.pumpWidget(ProviderScope(
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
            home: const Scaffold(
                body: SingleChildScrollView(child: Column(children: [MissedQuestionCard(), SickDaysCard()]))),
          ),
        )));
    await frames(t);
  }

  Future<void> tap(WidgetTester t, String label) async {
    final choice = find.text(label);
    await t.runAsync(() => t.tap(choice.evaluate().isEmpty ? find.text(label.toUpperCase()) : choice));
    await frames(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  }

  (String?, String?) answered() {
    final asked = MissedQuestionStore.instance.week(mon)!;
    return (asked.answer, asked.outcome);
  }

  testWidgets('three days: shown first, the missed workout moves to the free day, and back', (t) async {
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, '3 days');
    expect(find.textContaining(RegExp('^Tuesday: ')), findsOneWidget, reason: 'the missed one, moved');
    expect(find.textContaining(RegExp('^Wednesday: ')), findsOneWidget);
    expect(find.textContaining(RegExp('^Thursday: ')), findsNothing, reason: 'a rest day');
    final missed = row(mon)['workout_name'];
    await tap(t, 'Yes, switch');
    expect(answered(), ('no_gym', 'moved'));
    expect((row(tue)['workout_name'], row(tue).containsKey(kGymDayKey)), (missed, true));
    expect(row(wed).containsKey(kGymDayKey), isTrue);
    expect(row(thu)['type'], 'rest');
    expect(gymDays().first, '2031-06-13');

    expect(find.text('Until Thursday, 12 Jun'), findsOneWidget);
    expect(find.text('3 MORE DAYS'), findsNothing);
    await tap(t, 'I have a gym again');
    expect(find.byKey(const ValueKey('no-gym')), findsNothing);
    expect(gymDays().take(2), [tue, wed]);
    await end(t);
  });

  testWidgets('the missed workout could not move: said, nothing begins, and it can be tried again', (t) async {
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, '3 days');
    final free = row(tue);
    // Another screen finished something on that day meanwhile.
    Future<void> put(Map<String, dynamic> r) => t.runAsync(() => HiveService.instance.workoutBox.put('schedule_$tue', r));
    await put({...free, 'status': 'completed', 'completed_at': '${tue}T08:00:00'});
    await tap(t, 'Yes, switch');
    expect(find.text('Could not move it. Please try again.'), findsOneWidget);
    expect((NoGymService.instance.current(), MissedQuestionStore.instance.week(mon)?.answer), (null, null));
    await put(free);
    await tap(t, 'Yes, switch');
    expect(answered(), ('no_gym', 'moved'));
    await end(t);
  });

  testWidgets('the last day asks for more; a single day does not', (t) async {
    await t.runAsync(() => NoGymService.instance.start(mon, 3));
    clock(wed, '09:00');
    await pump(t);
    expect(find.text('Still no gym?'), findsOneWidget);
    await tap(t, '3 more days');
    expect(find.text('Until Saturday, 14 Jun'), findsOneWidget);
    await t.runAsync(() => NoGymService.instance.start(wed, 1));
    await frames(t);
    expect(find.text('Until Wednesday, 11 Jun'), findsOneWidget);
    expect(find.text('Still no gym?'), findsNothing);
    await end(t);
  });

  testWidgets('sick on the last day without a gym: still asked, below the sick days', (t) async {
    await t.runAsync(() async {
      await NoGymService.instance.start(mon, 3);
      SickDaysStore.instance.change({
        for (final d in [tue, wed, thu]) d: const SickDay(isProtected: true),
      });
    });
    clock(tue, '09:00');
    await pump(t);
    expect(find.text('Until Thursday, 12 Jun'), findsOneWidget);
    expect(find.text('NO GYM'), findsNothing, reason: 'nothing to say yet');
    clock(wed, '09:00');
    await t.pumpWidget(const SizedBox());
    await pump(t);
    expect(find.text('Until Thursday, 12 Jun'), findsOneWidget);
    expect(t.getTopLeft(find.text('Still no gym?')).dy, greaterThan(t.getTopLeft(find.text('Until Thursday, 12 Jun')).dy));
    await tap(t, '3 more days');
    expect(NoGymService.instance.current()!.until, '2031-06-14');
    expect(find.text('Still no gym?'), findsNothing);
    await end(t);
  });

  Future<void> evening(WidgetTester t, String length) async {
    await t.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {...box.get('profile') as Map, 'preferred_workout_time': '07:00'});
    });
    clock(mon, '20:30');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, length);
    await tap(t, 'Yes, switch');
    for (var i = 0; i < 40 && answered().$2 == null; i++) {
      await frames(t);
    }
  }

  testWidgets('asked in the evening: a day without a gym is tomorrow', (t) async {
    await evening(t, '1 day');
    final period = NoGymService.instance.current()!;
    expect((period.from, period.until, period.asks), (tue, tue, false));
    expect(answered(), ('no_gym', 'moved'));
    expect(row(tue).containsKey(kGymDayKey), isTrue);
    await end(t);
  });

  testWidgets('asked in the evening, from now on: today is not built again', (t) async {
    await evening(t, 'From now on');
    expect(gymDays(), [mon]);
    await end(t);
  });

  testWidgets('no: nothing changes', (t) async {
    clock(tue, '09:00');
    await pump(t);
    final before = gymDays();
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, 'A week');
    await tap(t, 'No, keep my plan');
    expect(answered(), ('no_gym', 'not_now'));
    expect(gymDays(), before);
    expect(find.byKey(const ValueKey('missed-question')), findsNothing);
    await end(t);
  });

  testWidgets('from now on: the profile and the plan from today on', (t) async {
    clock(tue, '09:00');
    await pump(t);
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, 'From now on');
    expect(find.textContaining('You can switch back any time in Edit Profile.'), findsOneWidget);
    await tap(t, 'Yes, switch');
    for (var i = 0; i < 40 && answered().$2 == null; i++) {
      await frames(t);
    }
    final profile = HiveService.instance.userBox.get('profile') as Map;
    expect(profile['equipment_access'], 'bodyweight');
    expect(profile['equipment_exclusions'], isEmpty, reason: 'nothing of the old tier is left');
    expect(gymDays(), [mon], reason: 'only what is past');
    expect(answered(), ('no_gym', 'done'));
    expect(NoGymService.instance.current(), isNull);
    await end(t);
  });

  testWidgets('not offered with a bodyweight plan, while it runs, or switched off', (t) async {
    clock(tue, '09:00');
    Future<void> offered(bool yes, String why) async {
      await pump(t);
      await tap(t, 'Another reason');
      expect(find.text('What was it?'), findsOneWidget);
      expect(find.text('No gym'), yes ? findsOneWidget : findsNothing, reason: why);
      await end(t);
    }

    await offered(true, 'as usual');
    await t.runAsync(() => HiveService.instance.configBox.put(NoGymService.killSwitch, true));
    await offered(false, 'switched off');
    await t.runAsync(() async {
      await HiveService.instance.configBox.delete(NoGymService.killSwitch);
      await NoGymService.instance.start(tue, 1);
    });
    await offered(false, 'running');
    await t.runAsync(() async {
      await NoGymService.instance.gymAgain();
      final profile = HiveService.instance.userBox.get('profile') as Map;
      await HiveService.instance.userBox.put('profile', {...profile, 'equipment_access': 'bodyweight'});
    });
    await offered(false, 'a bodyweight plan');
  });

  testWidgets('a narrow phone with large text', (t) async {
    clock(tue, '09:00');
    await pump(t, width: 320, text: 1.6);
    await tap(t, 'Another reason');
    await tap(t, 'No gym');
    await tap(t, 'A week');
    expect(t.takeException(), isNull);
    await end(t);
  });
}
