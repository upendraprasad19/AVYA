// Sick days (first month 3b, plan docs/plans/2026-12-29-first-month-3b-sick-days.md):
// the budget rule, and the real service over real Hive with the real plan
// rebuild, extra week, swaps, templates and streak walk.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/sick_days_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../../helpers/hive_test_setup.dart';
import '../../helpers/legacy_freeze_path.dart';

// Week of Mon 10 to Sun 16 March 2031; "today" is Wednesday, 10:00 IST.
const mon = '2031-03-10', tue = '2031-03-11', wed = '2031-03-12', thu = '2031-03-13';
const fri = '2031-03-14', sat = '2031-03-15', sun = '2031-03-16';

final service = SickDaysService.instance;
final store = SickDaysStore.instance;
// ignore: deprecated_member_use
SwapService get swaps => SwapService.instance;

Map<String, dynamic> workout(String date, String name, {String status = 'planned'}) => {
      'date': date,
      'week': 1,
      'phase': 2,
      'day_of_week': DaySwapRules.utcDate(date).weekday - 1,
      'type': 'workout',
      'workout_name': name,
      'exercises': [
        {'exercise_name': '$name Press', 'sets': 3, 'reps': '8'}
      ],
      'status': status,
      if (status == 'completed') 'completed_at': '${date}T08:00:00',
    };
Map<String, dynamic> rest(String date) => {
      'date': date,
      'week': 1,
      'phase': 2,
      'type': 'rest',
      'workout_name': 'Rest Day',
      'exercises': <Map<String, dynamic>>[],
      'status': 'rest',
    };

Future<void> put(Map<String, dynamic> row) =>
    HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
Map<String, dynamic> row(String date) =>
    Map<String, dynamic>.from(HiveService.instance.workoutBox.get('schedule_$date') as Map);

/// A row without the stamps every write renews.
Map<String, dynamic> content(String date) =>
    row(date)..removeWhere((k, _) => k == 'updated_at_ms' || k == 'source');

void clock(String day, [int hour = 10]) =>
    setTestClockTo(DateTime.parse('${day}T${hour.toString().padLeft(2, '0')}:00:00+05:30'));

void main() {
  group('the budget', () {
    Map<String, bool> plan(List<String> days, List<String> used, {bool pro = false}) =>
        protectedSickDays(days, used: used, limit: sickProtectedLimit(isPro: pro));
    List<String> run(String from, int n) => [for (var i = 0; i < n; i++) DaySwapRules.addDays(from, i)];

    test('free 7 and PRO 21 in 90 days, then no more', () {
      expect(plan(run(mon, 9), []).values.where((p) => p), hasLength(7));
      expect(plan(run(mon, 30), [], pro: true).values.where((p) => p), hasLength(21));
      expect(plan(run(mon, 3), run('2031-03-01', 6)).values, [true, false, false]);
      expect(plan(run(mon, 3), run('2031-03-01', 7)).values, [false, false, false]);
    });
    test('a day counts for 90 days, itself included', () {
      final old = run(DaySwapRules.addDays(mon, -89), 1);
      final rest6 = run('2031-03-01', 6);
      expect(plan([mon], [...old, ...rest6]).values, [false]);
      expect(plan([mon], [DaySwapRules.addDays(mon, -90), ...rest6]).values, [true]);
    });
    test('the same days asked again are not counted twice', () {
      expect(plan(run(mon, 7), run(mon, 7)).values, everyElement(isTrue));
      // PRO ended: Monday does not count for itself, nor, unprotected now, for Tuesday.
      expect(protectedSickDays([mon, tue], used: [DaySwapRules.addDays(mon, -89), mon], limit: 1), {mon: false, tue: true});
    });
    test('said before the tap', () {
      expect(SickDaysCopy.offer({mon: true, tue: true, wed: true}),
          'For 3 days your workouts turn into rest days and my reminders stop. Your streak is protected. Your plan still ends on the same date.');
      expect(SickDaysCopy.offer({mon: false, tue: false}),
          'My reminders stop. Your protected days are used up, so your streak follows the normal rules.');
      expect(SickDaysCopy.offer({mon: true, tue: false, wed: false}),
          'My reminders stop for 3 days. You have 1 day of streak protection left: that workout turns into rest. On the other days your streak follows the normal rules. Your plan still ends on the same date.');
      expect(SickDaysCopy.until(DaySwapRules.utcDate(fri)), 'Until Friday, 14 Mar');
    });
  });

  group('the days', () {
    late Directory dir;
    setUp(useLegacyFreezePath);
    setUp(() async {
      dir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      store.debugReset();
      SwapService.debugOnPlanPushForTests = () {};
      clock(wed);
      await HiveService.instance.userBox.put('profile', {
        'id': 'A',
        'onboarding_completed_at': '2031-02-01T10:00:00Z',
        'primary_goal': 'build_muscle',
        'fitness_experience': 'beginner',
        'equipment_access': 'full_gym',
        'days_per_week': 4,
        'injuries': ['none'],
      });
      await put(workout(mon, 'Push', status: 'completed'));
      await put(workout(tue, 'Pull', status: 'completed'));
      await put(workout(wed, 'Legs'));
      await put(rest(thu));
      await put(workout(fri, 'Upper'));
      await put(workout(sat, 'Lower'));
      await put(rest(sun));
    });
    tearDown(() async {
      SwapService.debugOnPlanPushForTests = null;
      SyncService.pausedForSimulation = false;
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    test('one tap: three rest days, marked, and what belongs to the date stays', () async {
      await service.add(isPro: false);
      for (final d in [wed, thu, fri]) {
        expect((row(d)['type'], row(d)['status'], row(d)['reason']), ('rest', 'rest', 'sick'), reason: d);
        expect(row(d)['exercises'], isEmpty);
      }
      expect((row(wed)['week'], row(wed)['phase']), (1, 2));
      expect(content(sat), workout(sat, 'Lower'));
      expect(service.current(), (last: fri, daysLeft: 2, todayProtected: true));
      clock(fri);
      expect(service.current()!.daysLeft, 0);
      clock(sat);
      expect(service.current(), isNull);
    });

    test("I'm better: today and later come back as they were, the past stays", () async {
      await put({...workout(fri, 'Upper'), 'is_swapped': true, 'original_date': thu, 'arranged_at_ms': 7});
      final before = {for (final d in [wed, thu, fri]) d: content(d)};
      await service.add(isPro: false);
      clock(thu);
      await service.better();
      expect(content(thu), before[thu]);
      expect(content(fri), before[fri]);
      expect(row(wed)['reason'], 'sick');
      expect(service.current(), isNull);
      // Only the day that was one counts.
      expect(service.next(isPro: false), {thu: true, fri: true, sat: true});
      expect(store.all().entries.where((e) => !e.value.ended).map((e) => e.key), [wed]);
    });

    test('only protected days that were not ended use the budget', () async {
      final past = [for (var i = 0; i < 7; i++) DaySwapRules.addDays('2031-02-20', i)];
      store.change({for (final d in past) d: const SickDay(isProtected: false)});
      expect(service.next(isPro: false).values, everyElement(isTrue));
      store.change({for (final d in past) d: const SickDay(isProtected: true, ended: true)});
      expect(service.next(isPro: false).values, everyElement(isTrue));
    });

    test('sick again before the ended day had its row back: the workout is not lost', () async {
      await put({...workout(wed, 'Legs'), 'arranged_at_ms': 7});
      await service.add(isPro: false);
      expect(row(wed)['arranged_at_ms'], 7, reason: 'the newest arrangement of the day still wins');
      store.change({for (final e in store.all().entries) e.key: e.value.asEnded()});
      await service.add(isPro: false);
      await service.better();
      expect(row(wed)['workout_name'], 'Legs');
    });

    test('a workout done on a sick day is not touched', () async {
      await service.add(isPro: false);
      await put(workout(wed, 'Walk', status: 'completed'));
      await service.reconcile();
      expect(content(wed), workout(wed, 'Walk', status: 'completed'));
      await service.better();
      expect(content(wed), workout(wed, 'Walk', status: 'completed'));
    });

    test('a day already done is left out', () async {
      await put(workout(wed, 'Legs', status: 'completed'));
      expect(service.next(isPro: false).keys, [thu, fri]);
    });

    test('three more on the last day; again after better on the same day', () async {
      await service.add(isPro: false);
      clock(fri);
      expect(service.next(isPro: false).keys, [sat, sun, '2031-03-17']);
      await service.add(isPro: false);
      expect(row(sat)['reason'], 'sick');
      expect(service.current(), (last: '2031-03-17', daysLeft: 3, todayProtected: true));
      await service.better();
      expect(row(sat)['workout_name'], 'Lower');
      await service.add(isPro: false);
      expect(row(sat)['reason'], 'sick');
      await service.better();
      expect(content(sat), workout(sat, 'Lower'));
    });

    test('used up: the workout stays, marked, and is freed again', () async {
      store.change({for (var i = 0; i < 7; i++) DaySwapRules.addDays('2031-02-20', i): const SickDay(isProtected: true)});
      expect(service.next(isPro: false).values, everyElement(isFalse));
      expect(service.next(isPro: true).values, everyElement(isTrue));
      await service.add(isPro: false);
      expect(content(wed), {...workout(wed, 'Legs'), 'reason': 'sick'});
      expect(service.current()!.todayProtected, isFalse);
      await service.better();
      expect(content(wed), workout(wed, 'Legs'));
    });

    test('the streak: a protected day holds it, an unprotected one does not', () async {
      final repo = WorkoutRepository.instance;
      final had = repo.currentStreak();
      expect(had, greaterThan(0));
      await service.add(isPro: false);
      clock(sat);
      expect(repo.currentStreak(), had, reason: 'holds, does not grow');
      await put({...workout(wed, 'Legs'), 'reason': 'sick'});
      expect(repo.currentStreak(), 0, reason: 'the normal rule, no freeze left');
    });

    group('stays through a rebuild:', () {
      setUp(() async {
        final box = HiveService.instance.exerciseBox;
        for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map>()) {
          await box.put('${r['id'] ?? r['name']}', Map<String, dynamic>.from(r));
        }
        await MigratedKey.write('plan_start_date', '${mon}T00:00:00.000');
        await MigratedKey.write('plan_end_date', '2031-04-06T00:00:00.000');
      });

      Future<void> rebuild() => WorkoutScheduleReadService.instance.generateAndScheduleFromDate(
          goal: 'build_muscle', equipment: 'bodyweight', daysPerWeek: 6, fromDate: nowWall());

      test('Edit Profile: still sick, and better brings the new workout', () async {
        await service.add(isPro: false);
        await rebuild();
        for (final d in [wed, thu, fri]) {
          expect(isSickRestRow(row(d)), isTrue, reason: d);
        }
        expect(row(sat)['reason'], isNot('sick'));
        await service.better();
        final days = [wed, thu, fri].map(row).toList();
        expect(days.where((r) => r['type'] == 'workout'), isNotEmpty);
        for (final r in days) {
          expect(r['reason'], isNot('sick'));
          expect(r['workout_name'], isNot('Legs'), reason: 'the old plan is gone');
          expect((r['exercises'] as List).isNotEmpty, r['type'] == 'workout');
        }
      });

      test('Edit Profile with the days used up: the new workout, marked', () async {
        store.change({for (var i = 0; i < 7; i++) DaySwapRules.addDays('2031-02-20', i): const SickDay(isProtected: true)});
        await service.add(isPro: false);
        await rebuild();
        final workouts = [wed, thu, fri].map(row).where((r) => r['type'] == 'workout');
        expect(workouts, isNotEmpty);
        expect([wed, thu, fri].map((d) => row(d)['reason']), everyElement('sick'));
      });

      test('an extra week copies the workout of a sick day, not the rest', () async {
        await rebuild();
        final peak = [for (var i = 14; i < 21; i++) DaySwapRules.addDays(mon, i)];
        final names = [for (final d in peak) row(d)['workout_name']];
        clock(peak[1]);
        await service.add(isPro: true);
        clock('2031-04-07');
        expect(await WorkoutScheduleWriteService.instance.holdWeek(), HoldWeekOutcome.written);
        expect([for (var i = 0; i < 7; i++) row(DaySwapRules.addDays('2031-04-07', i))['workout_name']], names);
        expect([for (var i = 0; i < 7; i++) row(DaySwapRules.addDays('2031-04-07', i))['reason']],
            everyElement(isNot('sick')));
      });

      test('an extra week lays the sessions on the chosen days, the sick ones too', () async {
        await rebuild();
        clock('2031-03-25');
        await service.add(isPro: true);
        clock('2031-04-07');
        await HiveService.instance.userBox.put('profile',
            {...HiveService.instance.userBox.get('profile') as Map, 'days_per_week': 6});
        await MigratedKey.write('preferred_training_days', [0, 1, 2, 4, 5, 6]);
        expect(await WorkoutScheduleWriteService.instance.holdWeek(), HoldWeekOutcome.written);
        expect([for (var i = 0; i < 7; i++) row(DaySwapRules.addDays('2031-04-07', i))['type']],
            [for (var i = 0; i < 7; i++) i == 3 ? 'rest' : 'workout']);
      });

      test('a repeated phase pins the workouts of the sick days too', () async {
        clock(mon);
        await HiveService.instance.workoutBox.deleteAll(['schedule_$mon', 'schedule_$tue']);
        final read = WorkoutScheduleReadService.instance;
        await read.generateAndSchedule(
            goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 4, startDate: DateTime(2031, 3, 10));
        String pins() => '${read.buildRepeatPinsForAdvance(
            goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 4, experienceLevel: 'beginner', newPhase: 2)}';
        final before = pins();
        expect(before, isNot('null'));
        await service.add(isPro: true);
        expect([mon, tue, wed].map(row).where(isSickRestRow), hasLength(3));
        expect(pins(), before);
      });

      test('a phase that starts during the sick days', () async {
        clock(sun);
        await service.add(isPro: false);
        await WorkoutScheduleReadService.instance.generateAndSchedule(
            goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 4,
            startDate: DateTime(2031, 3, 17), phase: 3);
        expect(isSickRestRow(row('2031-03-17')), isTrue);
        expect(row('2031-03-17')['phase'], 3);
        await service.better();
        expect(row('2031-03-17')['type'], 'workout');
      });
    });

    test('after a restore the rows follow the store again', () async {
      await service.add(isPro: false);
      // An old copy of the week, and a late cloud status.
      await put(workout(fri, 'Upper'));
      await put({...row(wed), 'status': 'planned'});
      expect(await service.reconcile(), isTrue);
      expect(isSickRestRow(row(fri)), isTrue);
      expect(isSickRestRow(row(wed)), isTrue);
      expect(await service.reconcile(), isFalse, reason: 'nothing left to do');
      await service.better();
      expect(content(wed), workout(wed, 'Legs'));
      expect(content(fri), workout(fri, 'Upper'));
    });

    test('closed between the store and the row, each way', () async {
      store.change({for (final d in [wed, thu, fri]) d: const SickDay(isProtected: true)});
      await service.reconcile();
      expect(isSickRestRow(row(wed)), isTrue);
      store.change({for (final e in store.all().entries) e.key: e.value.asEnded()});
      await service.reconcile();
      expect(content(wed), workout(wed, 'Legs'));
    });

    test('switched off: no new hold on the rows, better still works', () async {
      await service.add(isPro: false);
      await HiveService.instance.configBox.put(SickDaysStore.killSwitch, true);
      await put(workout(fri, 'Upper'));
      expect(await service.reconcile(), isFalse);
      expect(service.onWrite(fri, workout(fri, 'Upper'), rebuild: false).refused, isFalse);
      await service.better();
      expect(content(wed), workout(wed, 'Legs'));
    });

    test('the week rows the server reads go out at once, and again until the days are over', () async {
      var pushes = 0;
      SwapService.debugOnPlanPushForTests = () => pushes++;
      await service.reconcile();
      expect(pushes, 0, reason: 'nobody is sick');
      await service.add(isPro: false);
      expect(pushes, 1);
      await service.reconcile();
      expect(pushes, 2, reason: 'the first may have been offline');
      await service.better();
      expect(pushes, 3);
      clock(sat);
      await service.reconcile();
      expect(pushes, 3);
    });

    test('a rebuild or an edit after better stands', () async {
      await service.add(isPro: false);
      await service.better();
      await put(workout(wed, 'Mine'));
      expect(await service.reconcile(), isFalse);
      expect(row(wed)['workout_name'], 'Mine');
    });

    test('an unprotected day that becomes protected elsewhere keeps a clean workout', () async {
      await put({...workout(wed, 'Legs'), 'reason': 'sick'});
      store.change({wed: const SickDay(isProtected: true)});
      await service.reconcile();
      expect(store.all()[wed]!.original!.containsKey('reason'), isFalse);
      await service.better();
      expect(content(wed), workout(wed, 'Legs'));
    });

    test('a day gone by is neither held nor made again', () async {
      await service.add(isPro: false);
      clock(sat);
      expect(service.onWrite(wed, workout(wed, 'Legs'), rebuild: false), (row: null, refused: false));
      await put(workout(wed, 'Legs'));
      expect(await service.reconcile(), isFalse);
      expect(row(wed)['reason'], isNull);
    });

    test('as planned: the workout of a sick day, protected or not', () async {
      await service.add(isPro: false);
      expect(service.asPlanned(row(wed))['workout_name'], 'Legs');
      expect(service.asPlanned({...workout(sat, 'Lower'), 'reason': 'sick'}), workout(sat, 'Lower'));
      expect(service.asPlanned(workout(sat, 'Lower')), workout(sat, 'Lower'));
    });

    test('a change while the rows are brought is not missed', () async {
      expect(await service.reconcile(), isFalse, reason: 'nothing to do is an end too');
      store.change({wed: const SickDay(isProtected: true)});
      final run = service.reconcile();
      await Future<void>.delayed(Duration.zero);
      store.change({...store.all(), sat: const SickDay(isProtected: true)});
      await service.reconcile();
      await run;
      expect((row(wed)['reason'], row(sat)['reason']), ('sick', 'sick'));
    });

    test('a day older than the budget looks back is forgotten', () {
      final old = DaySwapRules.addDays(wed, -SickDaysStore.keepDays);
      store.change({old: const SickDay(isProtected: true), DaySwapRules.addDays(old, -1): const SickDay(isProtected: true)});
      expect(store.all().keys, [old]);
    });

    test('nothing else may write the day', () async {
      await service.add(isPro: false);
      for (final source in [WriteSource.aiCoach, WriteSource.manual]) {
        final r = await WorkoutWriteService.instance
            .upsertScheduled(date: DaySwapRules.utcDate(wed), entry: workout(wed, 'Hotel'), source: source);
        expect(r.errorMessage, WorkoutWriteService.sickDayRefusedMessage);
      }
      await WorkoutScheduleWriteService.instance.markSkipped(DaySwapRules.utcDate(wed));
      expect(isSickRestRow(row(wed)), isTrue);
      expect(store.all()[wed]!.original!['workout_name'], 'Legs');
      // An extra week writes over it with the plan's own source.
      final week = await WorkoutWriteService.instance
          .upsertScheduled(date: DaySwapRules.utcDate(wed), entry: workout(wed, 'Peak'), source: WriteSource.schedSwap);
      expect(week.success, isTrue);
      expect(isSickRestRow(row(wed)), isTrue);
      expect(store.all()[wed]!.original!['workout_name'], 'Peak');
      final restored = await WorkoutWriteService.instance
          .upsertScheduled(date: DaySwapRules.utcDate(fri), entry: workout(fri, 'Upper'), source: WriteSource.restore);
      expect(restored.success, isTrue, reason: 'the restore replays; the rows are brought after it');
      expect(row(fri)['workout_name'], 'Upper');
      await service.reconcile();
      final done = await WorkoutWriteService.instance.upsertScheduled(
          date: DaySwapRules.utcDate(wed), entry: workout(wed, 'Walk', status: 'completed'), source: WriteSource.manual);
      expect(done.success, isTrue);
      expect(row(wed)['status'], 'completed');

      await HiveService.instance.workoutBox.put('tmpl_1', {'id': 'tmpl_1', 'name': 'Mine', 'exercises': []});
      // ignore: deprecated_member_use
      final assigned = await TemplateService.instance.assignTemplateToDate('tmpl_1', DaySwapRules.utcDate(fri));
      expect((assigned as AssignTemplateRejected).reason, AssignTemplateRejectionReason.sickDay);
      expect(HiveService.instance.workoutBox.containsKey('displaced_$fri'), isFalse);
    });

    test('no swap, no rescue, no question', () async {
      await service.add(isPro: false);
      for (final (a, b) in [(sat, thu), (sat, fri), (fri, sun)]) {
        final r = await swaps.swapDays(dateA: a, dateB: b, origin: DaySwapOrigin.homePicker, isPro: true);
        expect((r as DaySwapRefused).reason, DaySwapRefusal.sick, reason: '$a $b');
      }
      for (final (a, b) in [(sat, fri), (fri, sat)]) {
        final direct = await WorkoutWriteService.instance.swapScheduledDays(
            dateA: DaySwapRules.utcDate(a),
            dateB: DaySwapRules.utcDate(b),
            build: (live) => DaySwapRules.buildSwap(
                dateA: a, dateB: b, rowA: live.rowA!, rowB: live.rowB!, displacedA: null, displacedB: null, nowMs: 1));
        expect(direct.errorMessage, WorkoutWriteService.daySwapRefusedMessage);
      }
      expect(swaps.weekStates(wed).firstWhere((d) => d.date == fri).lock!.code, 'sick');

      // Used up: the row is a workout, and still nobody's to move or ask about.
      await put({...workout(wed, 'Legs'), 'reason': 'sick'});
      expect(swaps.missedOn(wed), isFalse);
      expect(
          DaySwapRules.isMissed(date: wed, row: row(wed), today: sat, hasLogs: false, inProgressDate: null), isFalse);
      clock(sun);
      await put(rest(sun));
      expect(swaps.weekStates(wed).firstWhere((d) => d.date == wed).lock, DaySwapRefusal.sick);
      expect(DaySwapRules.isRescueHost(row(thu)), isFalse);
    });

    test('nobody signed in: nothing is stored', () async {
      await HiveUserSession.closeAll();
      store.change({wed: const SickDay(isProtected: true)});
      await HiveUserSession.openForUser(kTestUserId);
      expect(store.all(), isEmpty);
    });
  });
}
