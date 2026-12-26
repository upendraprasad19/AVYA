// OI-538 Landing 3a: the coach is told the schedule the app shows.
//
// Behavioural, on real Hive, rows written by the app's own writers
// (`WorkoutWriteService.upsertScheduled` with the generator's row shape from
// `PlannedExercise.toMap`, and `TemplateService.assignTemplateToDate` for a
// template day). Each assertion compares the snapshot with the app's own rule:
// - S1 `today_workout.name` / `yesterday_workout.name` == `DaySwapCopy.titleOf`
//   (null for a moved / dropped row); `type`, `status`, `today_workout_name`
//   unchanged;
// - S2 `current_plan_summary.weekly_sessions` == the days Home's strip draws as
//   training (`calendarDayStatusOf`) grouped by name, exercise names from the
//   writers' `exercise_name` key;
// - S3 `week_lookahead[].name` null for a moved / dropped row;
// - S4 `progress.week_label` == Home's header (`homeWeekSegment(weekIdentity())`).
//
// Diagnose: docs/diagnoses/2026-12-01-coach-snapshot-schedule-as-shown-5b8e3d.md
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';

import '../helpers/hive_test_setup.dart';

List<Map<String, dynamic>> _exercises(List<String> names) => [
      for (var i = 0; i < names.length; i++)
        PlannedExercise(
          exerciseId: 'E${100 + i}',
          exerciseName: names[i],
          loggingType: 'weight_reps',
          sets: 3,
          reps: '8-12',
          restSeconds: 90,
        ).toMap(),
    ];

/// The generator's schedule row (`workout_schedule_read_service.dart:300-341`).
Map<String, dynamic> _genRow(DateTime date, String name,
        {String type = 'workout',
        String status = 'planned',
        List<String> exercises = const ['Bench Press'],
        Map<String, dynamic> extra = const {}}) =>
    {
      'date': formatDateKey(date),
      'week': 1,
      'phase': 1,
      'type': type,
      'status': status,
      'workout_name': name,
      'exercises': type == 'rest' ? <Map<String, dynamic>>[] : _exercises(exercises),
      ...extra,
    };

Future<void> _write(DateTime date, Map<String, dynamic> row) async {
  final r = await WorkoutWriteService.instance.upsertScheduled(
      date: date, entry: row, source: WriteSource.schedSwap);
  expect(r.success, isTrue, reason: 'seed write for ${formatDateKey(date)}');
}

DateTime _day(int offset) => nowWall().add(Duration(days: offset));

Map<String, dynamic> _ctx() => AiCoachRepository.instance.buildAiContext();

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  group('a mixed week', () {
    Future<void> seedWeek() async {
      await _write(_day(-1),
          _genRow(_day(-1), 'Rest Day', type: 'rest', status: 'rest'));
      await _write(_day(0), _genRow(_day(0), 'Push Day',
          exercises: ['Bench Press', 'Overhead Press']));
      // A rest hybrid (`DaySwapRules.isRestHybrid`: workout type, status rest,
      // no exercises). The strip draws it as rest and `titleOf` names it
      // `Rest day`.
      await _write(_day(1),
          _genRow(_day(1), 'Pull Day', status: 'rest', exercises: const []));
      // A pending row: drawn as none.
      await _write(_day(2), _genRow(_day(2), 'Legs Day', status: 'pending'));
      await _write(_day(3), _genRow(_day(3), 'Moved Day', status: 'moved'));
      await _write(_day(4), _genRow(_day(4), 'Dropped Day', status: 'dropped'));
      // A template day, written by the app's own template writer.
      await HiveService.instance.workoutBox.put('tmpl_arms', {
        'id': 'tmpl_arms',
        'type': 'template',
        'name': 'Arms',
        'exercises': [
          {'exercise_name': 'Barbell Curl', 'sets': 3, 'reps': '10'},
          {'exercise_name': 'Skull Crusher', 'sets': 3, 'reps': '10'},
        ],
      });
      final assigned = await TemplateService.instance
          .assignTemplateToDate('tmpl_arms', _day(5));
      expect(assigned, isA<AssignTemplateOk>());
      await _write(_day(6), _genRow(_day(6), 'Push Day',
          exercises: ['Bench Press', 'Overhead Press']));
    }

    test('S1: today and yesterday carry the app day title; raw keys unchanged',
        () async {
      await seedWeek();
      final ctx = _ctx();
      final tw = ctx['today_workout'] as Map;
      expect(tw['name'], 'Push Day');
      expect(tw['type'], 'workout');
      expect(tw['status'], 'planned');
      final yw = ctx['yesterday_workout'] as Map;
      expect(yw['name'], DaySwapCopy.restDay);
      expect(yw['type'], 'rest');
      // Unchanged on purpose: morning-alert reads this key from YESTERDAY's
      // pushed snapshot (Landing 4 fixes that job); it still falls back to
      // the row's type.
      expect(ctx['today_workout_name'], 'workout');
    });

    test('S2: weekly_sessions are the strip training days, grouped by name',
        () async {
      await seedWeek();
      final summary = _ctx()['current_plan_summary'] as Map<String, dynamic>;
      final sessions = (summary['weekly_sessions'] as List).cast<Map>();
      expect(sessions.map((s) => s['name']).toList(), ['Push Day', 'Arms']);
      expect(sessions[0]['dates'],
          [istDateStr(_day(0)), istDateStr(_day(6))]);
      expect(sessions[1]['dates'], [istDateStr(_day(5))]);
      // Exercise names come from the writers' `exercise_name` key.
      expect(
          (sessions[0]['exercises'] as List)
              .map((e) => (e as Map)['name'])
              .toList(),
          ['Bench Press', 'Overhead Press']);
      expect(
          (sessions[1]['exercises'] as List)
              .map((e) => (e as Map)['name'])
              .toList(),
          ['Barbell Curl', 'Skull Crusher']);
      expect((sessions[0]['exercises'] as List).first,
          {'name': 'Bench Press', 'sets': 3, 'reps': '8-12'});

      // The oracle: exactly the days Home's strip draws as training.
      final stripDays = <String>[
        for (var i = 0; i < 7; i++)
          if (isStripTrainingDay(calendarDayStatusOf(
              WorkoutScheduleService.instance.getScheduleForDate(_day(i)),
              isPast: false,
              isToday: i == 0)))
            istDateStr(_day(i)),
      ];
      final snapshotDays = [
        for (final s in sessions) ...(s['dates'] as List).cast<String>()
      ]..sort();
      expect(snapshotDays, stripDays..sort());
    });

    test('S3: week_lookahead gives no name to a moved or dropped day',
        () async {
      await seedWeek();
      final look = (_ctx()['week_lookahead'] as List).cast<Map>();
      Map byDate(int i) =>
          look.firstWhere((d) => d['date'] == istDateStr(_day(i)));
      expect(byDate(3)['name'], isNull);
      expect(byDate(3)['status'], 'moved');
      expect(byDate(4)['name'], isNull);
      expect(byDate(4)['status'], 'dropped');
      expect(byDate(0)['name'], 'Push Day');
      expect(byDate(1)['name'], DaySwapCopy.restDay); // rest hybrid
      expect(byDate(5)['name'], 'Arms');
    });
  });

  test('S1: a moved day today has no name; its raw status stays', () async {
    await _write(_day(0), _genRow(_day(0), 'Push Day', status: 'moved'));
    final tw = _ctx()['today_workout'] as Map;
    expect(tw['name'], isNull);
    expect(tw['status'], 'moved');
    expect(tw['type'], 'workout');
  });

  // B-pass 3a (seat A, M5): the today / yesterday null-name rule covers BOTH
  // terminal statuses, on both days.
  for (final status in ['moved', 'dropped']) {
    test('S1: a $status day has no name, today and yesterday', () async {
      await _write(_day(0), _genRow(_day(0), 'Push Day', status: status));
      await _write(_day(-1), _genRow(_day(-1), 'Pull Day', status: status));
      final ctx = _ctx();
      expect((ctx['today_workout'] as Map)['name'], isNull);
      expect((ctx['today_workout'] as Map)['status'], status);
      expect((ctx['yesterday_workout'] as Map)['name'], isNull);
      expect((ctx['yesterday_workout'] as Map)['status'], status);
    });
  }

  test('S2: a planned time reaches the coach with its unit (OI-759)', () async {
    final row = _genRow(_day(0), 'Core');
    row['exercises'] = [
      {'exercise_name': 'Plank', 'sets': 3, 'reps': '45', 'logging_type': 'timed'},
      {'exercise_name': 'Rowing Machine', 'sets': 1, 'reps': '10', 'logging_type': 'cardio'},
      {'exercise_name': 'Curl', 'sets': 3, 'reps': '10', 'logging_type': 'weight_reps'},
      {'exercise_name': 'Old Row', 'sets': 3, 'reps': 10},
      {'exercise_name': 'Incline Walk', 'sets': 1, 'reps': '2 km', 'logging_type': 'distance'},
    ];
    await _write(_day(0), row);
    final sessions = (_ctx()['current_plan_summary'] as Map)['weekly_sessions'] as List;
    expect([for (final e in (sessions.single as Map)['exercises'] as List) (e as Map)['reps']], ['45 sec', '10 min', '10', 10, '2000 m']);
  });

  test('S2: the week follows the app clock, not the device clock', () async {
    // B-pass 3a (seat A, M11): a fixed IST day the real clock is not.
    setTestClockTo(DateTime.utc(2026, 6, 10, 4, 30)); // Wed 10 Jun, 10:00 IST
    await _write(_day(0), _genRow(_day(0), 'Push Day'));
    await _write(_day(2), _genRow(_day(2), 'Legs Day'));
    final sessions = ((_ctx()['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .cast<Map>();
    expect(sessions.map((s) => s['name']).toList(), ['Push Day', 'Legs Day']);
    expect(sessions[0]['dates'], ['2026-06-10']);
    expect(sessions[1]['dates'], ['2026-06-12']);
  });

  test('S2: two days with one title but different exercises are two sessions',
      () async {
    // B-pass 3a (seat A, finding 4): grouping by title alone kept the first
    // day's list and dropped the second's.
    await _write(_day(0),
        _genRow(_day(0), 'Upper', exercises: ['Bench Press', 'Barbell Row']));
    await _write(_day(2),
        _genRow(_day(2), 'Upper', exercises: ['Overhead Press', 'Pull Up']));
    await _write(_day(4),
        _genRow(_day(4), 'Upper', exercises: ['Bench Press', 'Barbell Row']));
    final sessions = ((_ctx()['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .cast<Map>();
    expect(sessions, hasLength(2));
    expect(sessions.map((s) => s['name']).toSet(), {'Upper'});
    expect(sessions[0]['dates'], [istDateStr(_day(0)), istDateStr(_day(4))]);
    expect(sessions[1]['dates'], [istDateStr(_day(2))]);
    expect(
        (sessions[1]['exercises'] as List).map((e) => (e as Map)['name']),
        ['Overhead Press', 'Pull Up']);
  });

  test(
      'S2: same title and exercises with a different prescription are two '
      'sessions', () async {
    // Delta seat on the B-pass fold (P2): the key is the whole exercise list,
    // sets and reps included, so a heavy day and a light day of the same
    // lifts each keep their own numbers.
    List<Map<String, dynamic>> prescribed(int sets, String reps) => [
          PlannedExercise(
            exerciseId: 'E100',
            exerciseName: 'Back Squat',
            loggingType: 'weight_reps',
            sets: sets,
            reps: reps,
            restSeconds: 90,
          ).toMap(),
        ];
    await _write(_day(0),
        _genRow(_day(0), 'Legs', extra: {'exercises': prescribed(5, '5')}));
    await _write(_day(3),
        _genRow(_day(3), 'Legs', extra: {'exercises': prescribed(3, '12')}));
    final sessions = ((_ctx()['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .cast<Map>();
    expect(sessions, hasLength(2));
    expect(sessions[0]['dates'], [istDateStr(_day(0))]);
    expect((sessions[0]['exercises'] as List).single,
        {'name': 'Back Squat', 'sets': 5, 'reps': '5'});
    expect(sessions[1]['dates'], [istDateStr(_day(3))]);
    expect((sessions[1]['exercises'] as List).single,
        {'name': 'Back Squat', 'sets': 3, 'reps': '12'});
  });

  test('S2: a legacy exercise row with only `name` still names the exercise',
      () async {
    // B-pass 3a (seat A, M1): no current writer stores `name` alone (the
    // generator, the template service and the restore all store
    // `exercise_name`); an older row may. Hand-built on purpose.
    await HiveService.instance.workoutBox.put(
        'schedule_${formatDateKey(_day(1))}', {
      'date': formatDateKey(_day(1)),
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Old Day',
      'exercises': [
        {'name': 'Goblet Squat', 'sets': 3, 'reps': '10'},
      ],
    });
    final sessions = ((_ctx()['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .cast<Map>();
    expect((sessions.single['exercises'] as List).single,
        {'name': 'Goblet Squat', 'sets': 3, 'reps': '10'});
  });

  test('S1/S2: a day completed early keeps its raw status and its name',
      () async {
    // Today's row, completed yesterday: the read path demotes it to planned
    // for the strip; the coach's today_workout keeps the stored status.
    await _write(
        _day(0),
        _genRow(_day(0), 'Push Day', status: 'completed', extra: {
          'completed_at': _day(-1).toUtc().toIso8601String(),
        }));
    final ctx = _ctx();
    final tw = ctx['today_workout'] as Map;
    expect(tw['status'], 'completed');
    expect(tw['name'], 'Push Day');
    final sessions = ((ctx['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .cast<Map>();
    expect(sessions.single['name'], 'Push Day');
  });

  test('S2: a logged row follows the logged flag, as the strip does', () async {
    await _write(_day(1),
        _genRow(_day(1), 'Coach Log', type: 'logged', status: 'planned'));
    List names() => ((_ctx()['current_plan_summary'] as Map)['weekly_sessions']
            as List)
        .map((s) => (s as Map)['name'])
        .toList();
    await HiveService.instance.configBox
        .put('enable_logged_counts_as_phase_training_day', false);
    expect(names(), isEmpty);
    await HiveService.instance.configBox
        .put('enable_logged_counts_as_phase_training_day', true);
    expect(names(), ['Coach Log']);
  });

  test('S2: an empty week sends no sessions', () async {
    final summary = _ctx()['current_plan_summary'] as Map;
    expect(summary['weekly_sessions'], isEmpty);
  });

  group('S4: progress.week_label is Home header text', () {
    test('a plain week', () async {
      await MigratedKey.write('plan_start_date',
          istMidnight(nowWall()).subtract(const Duration(days: 8)).toIso8601String());
      final id = WorkoutScheduleService.instance.weekIdentity();
      final progress = _ctx()['progress'] as Map;
      expect(progress['week_label'], 'WK 2');
      expect(progress['week_label'],
          homeWeekSegment(holdOrdinal: id.holdOrdinal, weekInPhase: id.weekInPhase));
    });

    test('a hold week', () async {
      final planStart = DateTime(2026, 6, 1);
      final planEnd = planStart.add(const Duration(days: 27));
      await MigratedKey.write('plan_start_date', planStart.toIso8601String());
      await MigratedKey.write('plan_end_date', planEnd.toIso8601String());
      for (var d = 0; d < 28; d++) {
        final date = planStart.add(Duration(days: d));
        await _write(date, _genRow(date, 'Upper Body'));
      }
      // Clock inside the first hold week, then the real hold writer.
      setTestClockTo(DateTime(2026, 6, 29, 10));
      await WorkoutScheduleWriteService.instance.holdWeek();
      final progress = _ctx()['progress'] as Map;
      expect(progress['week_label'], 'HOLDING · H1');
    });
  });

  test('size: the never-trimmed keys of a heavy week, measured', () async {
    // 6 training days, 6 distinct sessions, 8 exercises each, long names.
    const long = 'Upper Body Strength and Hypertrophy Session';
    for (var i = 0; i < 7; i++) {
      final date = _day(i);
      if (i == 3) {
        await _write(date, _genRow(date, 'Rest Day', type: 'rest', status: 'rest'));
        continue;
      }
      await _write(
          date,
          _genRow(date, '$long ${String.fromCharCode(65 + i)}', exercises: [
            for (var e = 0; e < 8; e++) 'Dumbbell Single Arm Incline Press Variation $e',
          ]));
    }
    int keptCharsOf(Map<String, dynamic> ctx) => jsonEncode(<String, dynamic>{
          for (final k in AiSnapshotBuilder.trimKeepKeys)
            if (ctx.containsKey(k)) k: ctx[k],
        }).length;
    final ctx = _ctx();
    final keptChars = keptCharsOf(ctx);
    final sessionsChars = jsonEncode(
            (ctx['current_plan_summary'] as Map)['weekly_sessions'])
        .length;
    // ignore: avoid_print
    print('[size] kept set $keptChars chars; weekly_sessions $sessionsChars');
    // The plan's rule: above 7,500 the exercises go to the first two sessions
    // only. This fixture is the plan's heavy case; it must stay under it.
    expect(keptChars, lessThan(7500));

    // OI-538 Landing 4b-ii-a (B-pass seat B F3): the same heavy week with the
    // rank keys at their largest. Every current rank with a next rank, an
    // earned_at stamp, a 4-digit workout count, a 3-digit stored streak, the
    // write guard holding (restore_unsettled: a stamp, no last workout day).
    var worst = 0;
    var worstCode = '';
    for (final code in [
      'SD2', 'SD1', 'LS', 'PO', 'CPO', 'MCPO', 'SubLt', 'Lt', 'LtCdr', 'Cdr'
    ]) {
      await HiveService.instance.userBox.put('profile', {
        'current_rank_code': code,
        'current_rank_achieved_at': '2026-06-01T10:15:30.123Z',
        'onboarding_completed_at': '2026-01-01T10:15:30.123Z',
      });
      await HiveService.instance.userBox.put('progress', {
        'total_workouts_done': 1234,
        'deployments_complete': 1,
      });
      final c = _ctx();
      final n = keptCharsOf(c);
      if (n > worst) {
        worst = n;
        worstCode = code;
      }
    }
    // ignore: avoid_print
    print('[size] kept set worst case $worst chars (current rank $worstCode)');
    expect(worst, lessThanOrEqualTo(AiSnapshotBuilder.keptSetLimit));
    // PO (next CPO) is over the limit before the rule (7,555 measured): the
    // rule fires, the first two sessions keep their exercises, every later
    // one keeps only its name and dates.
    await HiveService.instance.userBox.put('profile', {
      'current_rank_code': 'PO',
      'current_rank_achieved_at': '2026-06-01T10:15:30.123Z',
      'onboarding_completed_at': '2026-01-01T10:15:30.123Z',
    });
    final sessions = (_ctx()['current_plan_summary'] as Map)['weekly_sessions']
        as List;
    expect(sessions.length, 6);
    for (var i = 0; i < sessions.length; i++) {
      final m = sessions[i] as Map;
      expect(m.containsKey('exercises'), i < 2, reason: 'session $i');
      expect(m['name'], isA<String>());
      expect(m['dates'], isNotEmpty);
    }
  });

  test('size rule: a snapshot under the kept-set limit keeps every exercise '
      'list (the rule never fires on a light week)', () async {
    for (var i = 0; i < 7; i++) {
      final date = _day(i);
      await _write(date,
          _genRow(date, 'Session ${String.fromCharCode(65 + i)}',
              exercises: ['Bench Press', 'Row']));
    }
    final sessions = (_ctx()['current_plan_summary'] as Map)['weekly_sessions']
        as List;
    expect(sessions.length, 7);
    for (final s in sessions) {
      expect((s as Map)['exercises'], isNotEmpty);
    }
  });
}
