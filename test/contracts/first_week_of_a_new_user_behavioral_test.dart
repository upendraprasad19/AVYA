// A new user's plan began on the Monday of the week they joined in, with ordinary workouts on the days before it. Somebody
// who signed up on a Saturday saw three missed workouts in red, and their first session was in the second week of the plan.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/phase_progress_reconciler.dart';
import 'package:icanbefitter/core/services/plan_integrity_reconciler.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/features/home/services/rest_day_line.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final service = WorkoutScheduleReadService.instance;

  // The week of Monday 5 July 2032: 5 Mon, 7 Wed, 8 Thu, 9 Fri, 10 Sat, 11 Sun.
  DateTime july(int d) => DateTime(2032, 7, d);
  void nowIs(int d) => setTestClockTo(DateTime(2032, 7, d, 11));

  setUp(() async {
    dir = await setUpHiveForTests();
    final rows = jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List;
    await HiveService.instance.exerciseBox.putAll({
      for (final r in rows.whereType<Map>()) '${r['id'] ?? r['name']}': Map<String, dynamic>.from(r),
    });
  });
  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  /// What onboarding does with its answers.
  Future<void> join(int day, {int daysPerWeek = 3}) async {
    nowIs(day);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await WorkoutScheduleService.instance.generateAndSchedule(
      goal: 'lose_fat',
      equipment: 'basic_gym',
      daysPerWeek: daysPerWeek,
      startDate: c
          .read(onboardingProvider.notifier)
          .resolveStartDate({'start_date': 'this_monday', 'days_per_week': '$daysPerWeek'}),
      joinedOn: istMidnight(nowWall()),
    );
  }

  Map<String, dynamic>? row(int d) => service.getScheduleForDate(july(d));
  List<CalendarDayStatus> strip() => [for (final d in stripWeek(service.getScheduleForDate, nowWall())) d.status];

  test('joined on Saturday, trains Monday, Wednesday, Friday: nothing is missed, week 1 begins on Monday', () async {
    await join(10);
    expect(service.getPlanStartDate(), july(12));
    expect(service.getPlanEndDate(), DateTime(2032, 8, 8));
    expect(strip(), everyElement(CalendarDayStatus.none));
    expect(row(12)!['type'], 'workout');
    expect(row(12)!['week'], 1);
    expect(service.getCurrentWeekNumber(), 1);
    expect(service.isPhaseExpired(), isFalse);
    expect(service.pastPhaseBlocks(), isEmpty);
    expect(service.lapseFacts(), (blankGapBeforePlan: 0, missedInPhase: 0));
    final next = service.nextPlannedSession()!;
    expect(next.date, july(12));
    expect(next.name, row(12)!['workout_name']);
  });

  test('joined on Wednesday: Monday is a day before they came, Wednesday keeps its session', () async {
    await join(7);
    expect(service.getPlanStartDate(), july(5));
    expect(row(5)!['reason'], 'pre_onboarding');
    expect(row(6)!['reason'], 'pre_onboarding');
    expect(row(5)!['status'], 'rest', reason: 'nothing to do, nothing missed');
    expect(classifyScheduleDay(row(5)), ScheduleDayKind.excluded);
    expect(strip().take(5), [
      CalendarDayStatus.rest,
      CalendarDayStatus.rest,
      CalendarDayStatus.planned,
      CalendarDayStatus.rest,
      CalendarDayStatus.planned,
    ]);
    expect(row(7)!['workout_day_index'], 1);
    expect(row(7)!['workout_name'], row(14)!['workout_name'], reason: 'the same session every Wednesday');
    expect(service.lapseFacts().missedInPhase, 0);
  });

  test('the last training day of the week still starts this week, the day after does not', () async {
    expect(WorkoutScheduleReadService.firstPlanStart(july(9), 3), july(5));
    expect(WorkoutScheduleReadService.firstPlanStart(july(10), 3), july(12));
    // Four, five and six days a week train on Saturday.
    for (final days in [4, 5, 6]) {
      expect(WorkoutScheduleReadService.firstPlanStart(july(10), days), july(5), reason: '$days');
      expect(WorkoutScheduleReadService.firstPlanStart(july(11), days), july(12), reason: '$days');
    }
    expect(WorkoutScheduleReadService.firstPlanStart(DateTime(2032, 12, 31), 3), DateTime(2032, 12, 27));
    expect(WorkoutScheduleReadService.firstPlanStart(DateTime(2033, 1, 1), 3), DateTime(2033, 1, 3));
  });

  test('a later phase is written as before: without a joining day every session has its row', () async {
    nowIs(8);
    await WorkoutScheduleService.instance.generateAndSchedule(
        goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, startDate: july(5), phase: 2);
    expect(row(5)!['type'], 'workout');
    expect(row(7)!['type'], 'workout');
  });

  test('a phase repeated by somebody who joined mid-week pins the session their first week had not', () async {
    await join(9);
    final pins = service.buildRepeatPinsForAdvance(
        goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, experienceLevel: 'beginner', newPhase: 2);
    expect(pins![0]!.a, [for (final e in row(19)!['exercises'] as List) '${(e as Map)['exercise_name']}'],
        reason: 'the repeat asks for the Monday session too');
    final names = service.previousPhaseNamesByDay();
    final monday = [
      for (final e in row(19)!['exercises'] as List) '${(e as Map)['exercise_name']}'.toLowerCase(),
    ];
    expect(monday, isNotEmpty);
    expect(names[0]!.a, monday, reason: 'week 3 holds the same exercises as week 1');
  });

  test('who trains at the weekend before the plan begins has finished no phase; Train shows that day', () async {
    await join(10);
    CurrentPlanData train() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c.read(currentPlanProvider);
    }

    expect(train().startsLater, isTrue);
    expect(train().todayWorkout, isNull, reason: "Monday's session is not today's");
    await HiveService.instance.workoutBox.put('tmpl_a', {
      'id': 'tmpl_a',
      'type': 'template',
      'name': 'Mine',
      'exercises': [
        {'exercise_name': 'Push Up', 'sets': 3, 'reps': '10'},
      ],
    });
    await TemplateService.instance.assignTemplateToDate('tmpl_a', july(10));
    expect(row(10)!['workout_name'], 'Mine');
    expect(service.pastPhaseBlocks(), isEmpty);
    expect(PhaseProgressReconciler.reconciledPhase(1, service.pastPhaseBlocks().length), isNull);
    expect(workoutDayForDate(nowWall())!.name, 'MINE');
    nowIs(12);
    expect(service.pastPhaseBlocks(), isEmpty, reason: 'nor once the plan runs');
    expect(train().startsLater, isFalse);
    expect(train().todayWorkout!.date, july(12));
  });

  /// The rows as they come back from the cloud, which has no column for the phase.
  Future<void> restored() async {
    final box = HiveService.instance.workoutBox;
    for (final key in box.keys.where((k) => '$k'.startsWith('schedule_')).toList()) {
      await box.put(key, {...box.get(key) as Map}..remove('phase'));
    }
  }

  test('a finished phase counts once, also with a workout on the weekend before it or before the next', () async {
    await join(10);
    Future<void> trained(DateTime d) => HiveService.instance.workoutBox.put('schedule_${dayKeyOf(DateTime.utc(d.year, d.month, d.day))}',
        {'date': dayKeyOf(DateTime.utc(d.year, d.month, d.day)), 'type': 'custom_template', 'workout_name': 'Mine', 'status': 'completed'});
    await trained(july(10));
    setTestClockTo(DateTime(2032, 8, 9, 11));
    await WorkoutScheduleService.instance.generateAndSchedule(
        goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, startDate: DateTime(2032, 8, 9), phase: 2);
    // The last weekend of the finished phase lies in the seven days before the new start.
    await trained(DateTime(2032, 8, 7));
    expect(service.pastPhaseBlocks(), hasLength(1));
    await restored();
    expect(service.pastPhaseBlocks(), hasLength(1), reason: 'the phase would rise to 3 for good');
    expect(service.pastPhaseBlocks().single.startDate, july(10));
  });

  test('a row exactly seven days before the plan is none', () async {
    await join(10);
    await HiveService.instance.workoutBox.put(
        'schedule_2032-07-05', {'date': '2032-07-05', 'type': 'workout', 'workout_name': 'Old', 'status': 'completed'});
    expect(service.pastPhaseBlocks(), isEmpty);
  });

  test('a sign-up tried again later in the week leaves no session of the first try behind', () async {
    await join(7);
    expect(row(9)!['status'], 'planned');
    // Wednesday's session was trained; Friday's was not.
    final box = HiveService.instance.workoutBox;
    await box.put('schedule_2032-07-07', {...box.get('schedule_2032-07-07') as Map, 'status': 'completed'});
    await join(10);
    expect(row(7)!['status'], 'completed');
    expect(service.getPlanStartDate(), july(12));
    for (final d in [5, 9]) {
      expect(row(d)!['reason'], 'pre_onboarding', reason: '$d');
    }
    expect(strip(), isNot(contains(CalendarDayStatus.missed)));
    expect(service.pastPhaseBlocks(), isEmpty);
  });

  test('tried again two weeks later: the first try is no phase and nothing missed', () async {
    await join(7);
    await join(21);
    expect(service.getPlanStartDate(), july(19));
    for (var d = 5; d < 19; d++) {
      expect(row(d)!['reason'], 'pre_onboarding', reason: '$d');
    }
    expect(service.pastPhaseBlocks(), isEmpty);
    // A day that was trained stays what it is, and so does one of a template.
    final box = HiveService.instance.workoutBox;
    await box.put('schedule_2032-07-07', {...box.get('schedule_2032-07-07') as Map, 'status': 'completed', 'reason': null});
    await box.put('schedule_2032-07-08',
        {'date': '2032-07-08', 'type': 'workout', 'workout_name': 'Mine', 'status': 'planned', 'template_id': 't'});
    await join(21);
    expect(row(7)!['status'], 'completed');
    expect(row(8)!['workout_name'], 'Mine');
  });

  test('a second phone takes the days before the user joined from the first', () async {
    await join(7);
    final box = HiveService.instance.workoutBox;
    final keys = [for (var d = 5; d < 12; d++) 'schedule_2032-07-${'$d'.padLeft(2, '0')}'];
    final cloud = {for (final k in keys) k: Map<String, dynamic>.from(box.get(k) as Map)};
    // The sign-in on the second phone writes the plan anew, from the start of the phase.
    await box.deleteAll(keys);
    await WorkoutScheduleService.instance.generateAndSchedule(
        goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, startDate: july(5));
    expect(strip().first, CalendarDayStatus.missed, reason: 'what it knows by itself');
    await PlanIntegrityReconciler.mergeScheduleBundleIntoHive(cloud);
    expect(strip(), isNot(contains(CalendarDayStatus.missed)));
    expect(row(5)!['reason'], 'pre_onboarding');
    expect(row(7)!['status'], 'planned');

    // What the user did or put there themselves stays.
    final before = cloud['schedule_2032-07-05']!;
    final session = {'date': '2032-07-05', 'type': 'workout', 'exercises': [{'exercise_name': 'Squat'}]};
    for (final own in [
      {...session, 'status': 'completed', 'workout_day_index': 0},
      {...session, 'status': 'planned', 'workout_day_index': 0, 'is_swapped': true},
      {...session, 'status': 'planned', 'template_id': 't'},
    ]) {
      expect(PlanIntegrityReconciler.mergeScheduleEntry(own, before)['exercises'], isNotEmpty, reason: '$own');
    }
  });

  test('the next session is found up to two weeks ahead', () async {
    await join(5);
    final box = HiveService.instance.workoutBox;
    for (var d = 5; d < 19; d++) {
      final k = 'schedule_2032-07-${'$d'.padLeft(2, '0')}';
      await box.put(k, {...box.get(k) as Map, 'type': 'rest', 'status': 'rest'});
    }
    expect(service.nextPlannedSession()?.date, july(19));
  });

  test('a week without days does not start later', () {
    expect(const CurrentPlanData(weeks: [[]]).startsLater, isFalse);
  });

  test('next Monday, asked on a Monday, is the one after', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(onboardingProvider.notifier).resolveStartDate({'start_date': 'next_monday'}, july(5)), july(12));
  });

  test('a session that was moved out of week 1 has no stand-in: the repeat fills that day fresh, as before', () async {
    await join(5);
    final box = HiveService.instance.workoutBox;
    await box.put('schedule_2032-07-05', {...box.get('schedule_2032-07-05') as Map, 'status': 'moved'});
    final pins = service.buildRepeatPinsForAdvance(
        goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, experienceLevel: 'beginner', newPhase: 2);
    expect(pins![1]!.a, isNotEmpty);
    expect(pins[0]?.a ?? const [], isEmpty);
  });

  test('a row eight days before the plan is a phase behind it, as before', () async {
    await join(10);
    await HiveService.instance.workoutBox.put(
        'schedule_2032-07-04', {'date': '2032-07-04', 'type': 'workout', 'workout_name': 'Old', 'status': 'completed'});
    expect(service.pastPhaseBlocks(), hasLength(1));
  });

  test('the wirings (source): one reading of the joining day, and the next session on both cards', () {
    String src(String p) => File(p).readAsStringSync();
    expect(src('lib/features/onboarding/providers/onboarding_provider.dart'), allOf(
        contains('final joinedOn = istMidnight(nowWall());\n      final startDate = resolveStartDate(a, joinedOn);'),
        contains('        joinedOn: joinedOn,\n')));
    expect(src('lib/features/home/screens/home_screen.dart'),
        contains('nextSession: nextSessionLabel(\n            istMidnight(nowWall()), ref.watch(nextSessionProvider)),'));
    expect(src('lib/features/train/screens/train/screen.dart'), contains('holdStatus.isHolding || plan.startsLater\n        ? workoutDayForDate(nowWall())'));
    expect(src('lib/features/train/screens/train/hero_cards.dart'), allOf(
        contains('if (isHolding || plan.startsLater) {'),
        contains('starts: plan.startsLater && !isHolding\n                      ? nextSessionLabel(')));
  });

  group('the words', () {
    NextSession on(int d) => (date: july(d), name: 'Full Body A');
    String line({bool trained = false, bool planned = false, NextSession? next}) =>
        restDayLine(today: july(10), hasTrained: trained, planned: planned, next: next);

    test('nobody is praised for a rest before the first workout', () {
      expect(line(next: on(12)), 'Your first workout is on Monday: Full Body A.');
      expect(line(planned: true, next: on(11)), 'Your first workout is tomorrow: Full Body A.');
      expect(line(), 'No workout planned for today.');
    });

    test('after it the rest day is earned, and says what comes', () {
      expect(line(trained: true, planned: true, next: on(12)),
          'Rest day! You have earned it! 🎉 Next: Full Body A, on Monday.');
      expect(line(trained: true, planned: true), 'Rest day! You have earned it! 🎉');
      expect(line(trained: true), 'No workout scheduled for today. A good day for active recovery!');
      expect(line(trained: true, next: on(17)),
          'No workout scheduled for today. A good day for active recovery! Next: Full Body A, on Saturday, 17 July.');
    });

    test('the card', () {
      expect(nextSessionLabel(july(10), on(12)), 'NEXT · MON · FULL BODY A');
      expect(nextSessionLabel(july(10), on(11)), 'NEXT · TOMORROW · FULL BODY A');
      expect(nextSessionLabel(july(10), on(17)), 'NEXT · SAT 17 JUL · FULL BODY A');
      expect(nextSessionLabel(july(10), null), isNull);
    });
  });

  test('a sick day past the protected ones keeps its workout, and is not named as the next one', () async {
    await join(7);
    final key = 'schedule_${dayKeyOf(DateTime.utc(2032, 7, 9))}';
    expect(service.nextPlannedSession()!.date, july(9));
    await HiveService.instance.workoutBox
        .put(key, {...HiveService.instance.workoutBox.get(key) as Map, 'reason': 'sick'});
    expect(service.nextPlannedSession()!.date, july(12));
  });

  test('a moved session is not the next one; a rest day is skipped', () async {
    await join(7);
    final key = 'schedule_${dayKeyOf(DateTime.utc(2032, 7, 9))}';
    await HiveService.instance.workoutBox
        .put(key, {...HiveService.instance.workoutBox.get(key) as Map, 'status': 'moved'});
    expect(service.nextPlannedSession()!.date, july(12));
  });
}
