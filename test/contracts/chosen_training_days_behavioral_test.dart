// AS5b-2, landing A (plan docs/plans/athlete-state-as5b2-training-days.md,
// D3): the days the user chose are remembered by the decision log and used by
// every path that builds or copies a week. The automatic next phase is in
// phase_build_running_signal_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/utils/date_utils.dart' show formatDateKey;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';

import '../helpers/hive_test_setup.dart';

const _t1 = ProposalCode.t1;

List<List<int>> _subsets(int size) => [
      for (var m = 0; m < 128; m++)
        if ([for (var i = 0; i < 7; i++) (m >> i) & 1].where((b) => b == 1).length ==
            size)
          [for (var i = 0; i < 7; i++) if ((m >> i) & 1 == 1) i],
    ];

void main() {
  test('layoutOn: every pair of day sets: the k-th session on the k-th chosen '
      'day, rest days in order on the others, nothing lost', () {
    var pairs = 0;
    for (var n = 0; n <= 7; n++) {
      for (final from in _subsets(n)) {
        for (final to in _subsets(n)) {
          final got = layoutOn(to,
              isSession: [for (var i = 0; i < 7; i++) from.contains(i)])!;
          expect([for (final d in to) got[d]], from, reason: '$from -> $to');
          expect({...got}, hasLength(7));
          final rests = [for (var i = 0; i < 7; i++) if (!to.contains(i)) got[i]];
          expect(rests, [...rests]..sort());
          pairs++;
        }
      }
    }
    expect(pairs, 3432);
  });

  test('layoutOn: no days, another number of sessions, not a week: null', () {
    final mwf = [true, false, true, false, true, false, false];
    expect(layoutOn(null, isSession: mwf), isNull);
    expect(layoutOn([0, 1], isSession: mwf), isNull);
    expect(layoutOn([0, 1, 2, 3], isSession: mwf), isNull);
    expect(layoutOn([0, 1, 2], isSession: mwf.sublist(1)), isNull);
  });

  group('on real Hive', () {
    late Directory tmp;
    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      SyncService.pausedForSimulation = true;
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(true);
    });
    tearDown(() async {
      SyncService.pausedForSimulation = false;
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Future<void> decide(ProposalDecisionKind kind, {Object? value}) async {
      final e = ProposalDecisionStore.add(_t1, 't1', kind,
          variant: kind == ProposalDecisionKind.accepted
              ? ProposalVariant.full
              : null,
          payload: value == null ? const {} : {kProposalValueKey: value});
      expect(await ProposalDecisionStore.append(e, expectedOwner: kTestUserId),
          isTrue);
    }

    Future<void> accept(Object? value) =>
        decide(ProposalDecisionKind.accepted, value: value);

    group('chosenTrainingDays', () {
      test('nothing chosen: null; an accept: its ISO days from 0, ascending',
          () async {
        expect(chosenTrainingDays(3), isNull);
        await accept([7, 1, 3]);
        expect(chosenTrainingDays(3), [0, 2, 6]);
        expect(chosenTrainingDays(4), isNull, reason: 'another number of days');
      });

      test('the last accept that fits; a later no or stop changes nothing',
          () async {
        await accept([1, 2, 4, 6]);
        await accept([2, 4, 6]);
        await accept([1, 3, 5]);
        await decide(ProposalDecisionKind.stop);
        await decide(ProposalDecisionKind.notNow, value: [2, 4, 7]);
        expect(chosenTrainingDays(3), [0, 2, 4]);
        expect(chosenTrainingDays(4), [0, 1, 3, 5], reason: '4, then 3, then 4');
      });

      test('another code, or a value that is not such a list, is no choice',
          () async {
        final e = ProposalDecisionStore.add(
            ProposalCode.t2, 'k', ProposalDecisionKind.accepted,
            variant: ProposalVariant.full,
            payload: {kProposalValueKey: [1, 3, 5]});
        await ProposalDecisionStore.append(e, expectedOwner: kTestUserId);
        for (final bad in <Object?>[
          null, 'mon', 3, [1, 3], [1, 3, 3], [1, 3, 3, 5], [0, 3, 5], [1, 3, 8], //
          [1, 3, '5'], [1.0, 3, 5],
        ]) {
          await accept(bad);
          expect(chosenTrainingDays(3), isNull, reason: '$bad');
        }
        await accept([1, 7, 4]);
        expect(chosenTrainingDays(3), [0, 3, 6]);
      });

      test('the stored key by the same test, 0 = Monday, after the log',
          () async {
        await MigratedKey.write('preferred_training_days', [6, 0, 2]);
        expect(chosenTrainingDays(3), [0, 2, 6]);
        expect(chosenTrainingDays(4), isNull);
        await accept([2, 4, 6]);
        expect(chosenTrainingDays(3), [1, 3, 5]);
        await ProposalsFlag.debugSet(false);
        expect(chosenTrainingDays(3), [0, 2, 6], reason: 'OFF: the key only');
        await MigratedKey.write('preferred_training_days', [1, 2, 7]);
        expect(chosenTrainingDays(3), isNull);
      });

      test('kept over a sign-out through the cloud rows; nothing signed out',
          () async {
        await accept([1, 3, 5]);
        final rows = [
          for (final e in ProposalDecisionStore.owed())
            {
              ...ProposalDecisionStore.rowOf(e, kTestUserId),
              'created_at': '2026-12-23T08:00:00+00:00',
            }
        ];
        await HiveService.instance.userBox.clear();
        await HiveUserSession.closeAll();
        expect(chosenTrainingDays(3), isNull);
        await HiveUserSession.openForUser(kTestUserId);
        expect(chosenTrainingDays(3), isNull, reason: 'the log is not read yet');
        await ProposalDecisionStore.mergeCloudRows(rows,
            expectedOwner: kTestUserId);
        expect(chosenTrainingDays(3), [0, 2, 4]);
      });
    });

    group('the coach planner', () {
      setUp(() async {
        final box = HiveService.instance.exerciseBox;
        for (final r in (jsonDecode(
                File('assets/data/exercise_library.json').readAsStringSync())
            as List).whereType<Map>()) {
          await box.put((r['id'] ?? r['name']).toString(),
              Map<String, dynamic>.from(r));
        }
        await HiveService.instance.userBox.put('profile', {
          'primary_goal': 'build_muscle',
          'equipment_access': 'full_gym',
          'days_per_week': 3,
          'fitness_experience': 'intermediate',
        });
      });

      Future<List<Map<String, dynamic>>> rows(int weeks, {String? start}) async =>
          (await RegeneratePlanPlanner.instance
                  .plan(weeks: weeks, startDate: start))
              .rawSchedules;
      List<(String, int, int, int)> sessions(List<Map<String, dynamic>> rs) => [
            for (final r in rs)
              if (r['type'] == 'workout')
                (r['date'] as String, r['workout_day_index'] as int,
                    r['week'] as int, r['day_of_week'] as int),
          ];

      test('no choice: the pattern counts from the start day, as before',
          () async {
        // Wednesday 23 December 2026; three days a week = days 0, 2, 4.
        expect(sessions(await rows(1, start: '2026-12-23')), [
          ('2026-12-23', 0, 1, 0),
          ('2026-12-25', 1, 1, 2),
          ('2026-12-27', 2, 1, 4),
        ]);
      });

      test('no choice, every row of four weeks cut by the phase end: the date '
          'list, the pattern from the start day, the weeks counted from it',
          () async {
        await MigratedKey.write(
            'plan_end_date', DateTime(2027, 1, 14).toIso8601String());
        final got = await rows(4, start: '2026-12-23');
        expect(got, hasLength(23));
        for (final (i, r) in got.indexed) {
          final at = const [0, 2, 4].indexOf(i % 7);
          final d = DateTime(2026, 12, 23 + i);
          expect([
            r['date'], r['week'], r['day_of_week'], r['type'], r['status'], //
            r['workout_day_index'],
          ], [
            formatDateKey(d), i ~/ 7 + 1, i % 7, //
            at < 0 ? 'rest' : 'workout', at < 0 ? 'rest' : 'planned',
            at < 0 ? null : at,
          ], reason: '$d');
        }
        final plan = (await RegeneratePlanPlanner.instance
                .plan(weeks: 4, startDate: '2026-12-23'))
            .plan;
        expect([for (final d in plan.firstWeek) d.date],
            ['2026-12-23', '2026-12-25', '2026-12-27']);
        expect(plan.additionalDaysCount, 7);
      });

      test('chosen Mon Wed Fri, from a Wednesday: weekdays, the calendar '
          'week\'s own workout, nothing dropped, the same dates covered',
          () async {
        await accept([1, 3, 5]);
        final one = await rows(1, start: '2026-12-23');
        expect(sessions(one), [
          ('2026-12-23', 1, 1, 2),
          ('2026-12-25', 2, 1, 4),
          ('2026-12-28', 0, 2, 0),
        ]);
        expect([for (final r in one) r['date']], [
          for (var d = 23; d < 30; d++) '2026-12-$d',
        ]);
        final four = await rows(4, start: '2026-12-23');
        expect(sessions(four), hasLength(12));
        expect(four, hasLength(28));
        expect(four.last['date'], '2027-01-19');
        final preview = (await RegeneratePlanPlanner.instance
                .plan(weeks: 4, startDate: '2026-12-23'))
            .plan;
        expect([for (final d in preview.firstWeek) d.date],
            ['2026-12-23', '2026-12-25', '2026-12-28']);
        expect(preview.additionalDaysCount, 9);
      });

      test('from a Monday, and cut by the phase end on a Sunday', () async {
        await accept([2, 4, 7]);
        await MigratedKey.write(
            'plan_end_date', DateTime(2027, 1, 3).toIso8601String());
        expect(sessions(await rows(4, start: '2026-12-21')), [
          ('2026-12-22', 0, 1, 1),
          ('2026-12-24', 1, 1, 3),
          ('2026-12-27', 2, 1, 6),
          ('2026-12-29', 0, 2, 1),
          ('2026-12-31', 1, 2, 3),
          ('2027-01-03', 2, 2, 6),
        ]);
      });

      test('from today inside a phase: each row carries its calendar week',
          () async {
        await accept([1, 3, 5]);
        final now = DateTime.now();
        final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
        final planStart = DateTime(monday.year, monday.month, monday.day - 7);
        await MigratedKey.write('plan_start_date', planStart.toIso8601String());
        final got = await rows(2);
        expect(got, hasLength(14));
        for (final r in got) {
          final d = DateTime.parse(r['date'] as String);
          expect(r['week'],
              WorkoutScheduleReadService.rawWeekNumberFor(d, planStart));
          expect(r['day_of_week'], d.weekday - 1);
          expect(r['type'] == 'workout', [1, 3, 5].contains(d.weekday));
        }
      });
    });

    test('the first plan, built by the Train screen\'s own provider', () async {
      final box = HiveService.instance.exerciseBox;
      for (final r in (jsonDecode(
              File('assets/data/exercise_library.json').readAsStringSync())
          as List).whereType<Map>()) {
        await box.put((r['id'] ?? r['name']).toString(),
            Map<String, dynamic>.from(r));
      }
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'build_muscle',
        'equipment_access': 'full_gym',
        'days_per_week': 3,
        'fitness_experience': 'intermediate',
      });
      await accept([2, 5, 7]);
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(c.dispose);
      c.listen(currentPlanProvider, (_, _) {});
      final read = WorkoutScheduleReadService.instance;
      for (var i = 0; i < 400 && read.getPlanEndDate() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      final start = read.getPlanStartDate()!;
      DateTime day(int i) => DateTime(start.year, start.month, start.day + i);
      Map? row(int i) => HiveService.instance.workoutBox
          .get('schedule_${formatDateKey(day(i))}') as Map?;
      for (var i = 0; i < 400 && row(27) == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      for (var i = 0; i < 28; i++) {
        expect(row(i)!['type'] == 'workout', [2, 5, 7].contains(day(i).weekday),
            reason: '${day(i)}');
      }
    });

    group('the hold week', () {
      // Monday 2026-06-01 to Sunday 2026-06-28; sessions Mon Tue Thu.
      final planStart = DateTime(2026, 6, 1);
      final hold = DateTime(2026, 6, 29);
      String key(DateTime d) => 'schedule_${formatDateKey(d)}';
      Map<String, dynamic> row(int i) => Map<String, dynamic>.from(
          HiveService.instance.workoutBox
              .get(key(hold.add(Duration(days: i)))) as Map);
      List<String> names() => [for (var i = 0; i < 7; i++) row(i)['workout_name']];

      setUp(() async {
        setTestClockTo(DateTime(2026, 7, 1, 9)); // the Wednesday after
        await HiveService.instance.userBox.put('profile', {'days_per_week': 3});
        await MigratedKey.write('plan_start_date', planStart.toIso8601String());
        await MigratedKey.write('plan_end_date',
            planStart.add(const Duration(days: 27)).toIso8601String());
        for (var i = 0; i < 28; i++) {
          final d = planStart.add(Duration(days: i));
          final k = const [0, 1, 3].indexOf(i % 7);
          await HiveService.instance.workoutBox.put(key(d), {
            'date': formatDateKey(d),
            'phase': 1,
            'week': i ~/ 7 + 1,
            'day_of_week': i % 7,
            'type': k < 0 ? 'rest' : 'workout',
            'workout_name': k < 0 ? 'Rest ${i % 7}' : 'S$k',
            if (k >= 0) 'workout_day_index': k,
            'exercises': k < 0 ? <Map<String, dynamic>>[] : [{'name': 'E$k'}],
            'status': k < 0 ? 'rest' : 'planned',
          });
        }
      });

      const copied = ['S0', 'S1', 'Rest 2', 'S2', 'Rest 4', 'Rest 5', 'Rest 6'];
      Future<void> run() async => expect(
          await WorkoutScheduleWriteService.instance.holdWeek(),
          HoldWeekOutcome.written);

      test('no choice, or one for another number of days: day for day',
          () async {
        await accept([1, 2, 3, 4]);
        await run();
        expect(names(), copied);
      });

      test('chosen Tue Thu Sat: the sessions in order on those days, every '
          'stamp the date\'s own', () async {
        await accept([2, 4, 6]);
        await run();
        expect(names(),
            ['Rest 2', 'S0', 'Rest 4', 'S1', 'Rest 5', 'S2', 'Rest 6']);
        for (var i = 0; i < 7; i++) {
          final r = row(i);
          expect([r['date'], r['day_of_week'], r['week'], r['is_hold'], r['hold_ordinal']],
              [formatDateKey(hold.add(Duration(days: i))), i, 5, true, 1]);
          final session = [1, 3, 5].contains(i);
          expect(r['status'], session ? 'planned' : 'rest');
          if (session) {
            expect((r['exercises'] as List).single, {'name': 'E${i ~/ 2}'});
            expect(r['workout_day_index'], i ~/ 2);
          }
        }
      });

      test('a session the coach moved counts once, so the chosen days are '
          'used (OI-734)', () async {
        await accept([2, 4, 6]);
        final box = HiveService.instance.workoutBox;
        Map at(int d) =>
            box.get(key(planStart.add(Duration(days: 14 + d)))) as Map;
        Future<void> put(int d, Map r) =>
            box.put(key(planStart.add(Duration(days: 14 + d))), r);
        // Tuesday's session goes to Friday, as the coach's reschedule leaves it.
        await put(4, {...at(1), 'date': at(4)['date'], 'day_of_week': 4});
        await put(1, {...at(1), 'status': 'moved', 'moved_to': at(4)['date']});
        await run();
        // In week order: Mon S0, Thu S2, Fri S1.
        expect([for (final n in names()) if (!n.startsWith('Rest')) n],
            ['S0', 'S2', 'S1']);
        for (var i = 0; i < 7; i++) {
          expect(row(i)['type'] == 'workout', [1, 3, 5].contains(i));
          expect(row(i)['day_of_week'], i);
        }
      });

      test('the fourth hold copies week 4, on the chosen days', () async {
        await accept([2, 4, 6]);
        final box = HiveService.instance.workoutBox;
        for (var i = 21; i < 28; i++) {
          final k = key(planStart.add(Duration(days: i)));
          final r = Map<String, dynamic>.from(box.get(k) as Map);
          await box.put(k, {...r, 'workout_name': 'W4 ${r['workout_name']}'});
        }
        for (var n = 0; n < 4; n++) {
          setTestClockTo(DateTime(2026, 7, 1 + 7 * n, 9));
          await run();
          expect(row(7 * n + 1)['workout_name'], n < 3 ? 'S0' : 'W4 S0');
        }
        expect([row(22)['hold_ordinal'], row(24)['workout_name']], [4, 'W4 S1']);
      });

      test('a profile without days per week counts as four, as in the '
          'generators', () async {
        await HiveService.instance.userBox.put('profile', {'primary_goal': 'x'});
        await accept([1, 2, 3, 4]);
        await run();
        expect(names(), copied, reason: 'four chosen, three sessions');
        final box = HiveService.instance.workoutBox;
        for (var i = 0; i < 7; i++) {
          await box.delete(key(hold.add(Duration(days: i))));
        }
        await MigratedKey.write('plan_end_date',
            planStart.add(const Duration(days: 27)).toIso8601String());
        final extra = key(planStart.add(const Duration(days: 18)));
        await box.put(extra, {
          ...box.get(extra) as Map,
          'type': 'workout', 'workout_name': 'S3', 'status': 'planned', //
        });
        await run();
        expect(names(), ['S0', 'S1', 'S2', 'S3', 'Rest 2', 'Rest 5', 'Rest 6']);
      });

      test('a completed day keeps its row; the others are laid out', () async {
        await accept([2, 4, 6]);
        await HiveService.instance.workoutBox.put(key(hold), {
          'date': formatDateKey(hold), 'type': 'workout', 'status': 'completed', //
          'workout_name': 'Mine', 'exercises': [], 'phase': 1,
        });
        await run();
        expect(names(), ['Mine', 'S0', 'Rest 4', 'S1', 'Rest 5', 'S2', 'Rest 6']);
      });

      test('a source week with a missing row, or another number of sessions: '
          'day for day', () async {
        await accept([2, 4, 6]);
        final box = HiveService.instance.workoutBox;
        final peak = planStart.add(const Duration(days: 14));
        final gone = box.get(key(peak.add(const Duration(days: 6))));
        await box.delete(key(peak.add(const Duration(days: 6))));
        await run();
        expect([for (var i = 0; i < 6; i++) row(i)['workout_name']],
            copied.take(6));
        for (var i = 0; i < 7; i++) {
          await box.delete(key(hold.add(Duration(days: i))));
        }
        await MigratedKey.write('plan_end_date',
            planStart.add(const Duration(days: 27)).toIso8601String());
        await box.put(key(peak.add(const Duration(days: 6))),
            {...gone as Map, 'type': 'workout', 'workout_name': 'Extra'});
        await run();
        expect(names(), [...copied.take(6), 'Extra']);
      });
    });
  });

  test('every path that builds a week asks chosenTrainingDays, for its own '
      'number of days; nothing else in lib/ reads the key', () {
    String src(String p) => File(p).readAsStringSync();
    for (final (file, call, times) in [
      ('lib/features/train/providers/train_provider.dart',
          'final preferredDays = chosenTrainingDays(daysPerWeek);', 1),
      ('lib/features/profile/screens/edit_profile_screen.dart',
          'final preferredDays = chosenTrainingDays(_daysPerWeek);', 1),
      ('lib/shared/services/pro_phase_advance.dart',
          'final preferredDays = chosenTrainingDays(daysPerWeek);', 1),
      ('lib/shared/services/pro_phase_advance.dart',
          'preferredDays: chosenTrainingDays(daysPerWeek),', 1),
    ]) {
      expect(call.allMatches(src(file)).length, times, reason: '$file: $call');
    }
    for (final f in [
      'lib/features/train/providers/train_provider.dart',
      'lib/features/profile/screens/edit_profile_screen.dart',
      'lib/shared/services/pro_phase_advance.dart',
    ]) {
      expect('preferredDays: preferredDays,'.allMatches(src(f)).length, 1,
          reason: f);
    }
    expect(
        [
          for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
            if (f.path.endsWith('.dart') &&
                RegExp(r"read<[^>]*>\(\s*'preferred_training_days'")
                    .hasMatch(f.readAsStringSync()))
              f.path,
        ]..sort(),
        ['lib/features/train/services/chosen_training_days.dart']);
  });
}
