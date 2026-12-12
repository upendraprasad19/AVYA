// Landing 2a (diagnose b3d5f8): a coach preview must not say a workout will be
// replaced when that workout is no longer on the day. A `moved` / `dropped`
// schedule row is an audit record: it keeps the old workout's NAME, but the
// workout itself lives on the day it moved to (or was dropped). The three
// planners used `existing is Map && !isCompleted`, so the preview read
// "replaces Push Day" / "was: Push Day" for a workout that was in fact safe.
//
// Driven through the REAL planners (real PlanGenerator, real exercise
// library); each test also checks that a live planned day still reads as
// replaced, so the fix cannot pass by returning false for everything.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    final exBox = HiveService.instance.exerciseBox;
    final rows =
        jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
            as List;
    for (final r in rows.whereType<Map>()) {
      await exBox.put(
          (r['id'] ?? r['name']).toString(), Map<String, dynamic>.from(r));
    }
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  Future<void> seedRow(String date, String status, String name) =>
      HiveService.instance.workoutBox.put('schedule_$date', {
        'date': date,
        'type': 'workout',
        'workout_name': name,
        'status': status,
        if (status == 'moved') 'moved_to': '2099-01-01',
        'exercises': const <Map<String, dynamic>>[],
      });

  test('hotel workout: a moved day is a new day, a planned day is replaced',
      () async {
    final first = await HotelWorkoutPlanner.instance.plan(days: 3);
    expect(first.days.length, 3);
    final movedDay = first.days[0].date;
    final droppedDay = first.days[1].date;
    final plannedDay = first.days[2].date;
    await seedRow(movedDay, 'moved', 'Push Day');
    await seedRow(droppedDay, 'dropped', 'Legs Day');
    await seedRow(plannedDay, 'planned', 'Pull Day');

    final again = await HotelWorkoutPlanner.instance.plan(days: 3);
    HotelWorkoutDay on(String d) => again.days.singleWhere((x) => x.date == d);

    expect(on(movedDay).replacing, isFalse,
        reason: 'pre-fix: "replaces" for a workout that had moved away');
    expect(on(droppedDay).replacing, isFalse);
    expect(on(plannedDay).replacing, isTrue);
    expect(on(movedDay).willSkip, isFalse,
        reason: 'the day is still written (recorded decision d6b9c7)');
    expect(again.rawSchedules.map((s) => s['date']), contains(movedDay));
  });

  test('regenerate plan: a moved day is a new day, a planned day is replaced',
      () async {
    final now = nowWall();
    final midnight = DateTime(now.year, now.month, now.day);
    await MigratedKey.write('plan_start_date',
        midnight.subtract(const Duration(days: 7)).toIso8601String());
    await MigratedKey.write('plan_end_date',
        midnight.add(const Duration(days: 20)).toIso8601String());

    Future<RegeneratePlanResult> plan() async =>
        (await RegeneratePlanPlanner.instance.plan(
          weeks: 2,
          goal: 'general_fitness',
          equipment: 'full_gym',
          daysPerWeek: 4,
        ))
            .plan;

    final first = await plan();
    expect(first.firstWeek.length, greaterThanOrEqualTo(2),
        reason: 'the fixture needs two workout days in the first week');
    final movedDay = first.firstWeek[0].date;
    final plannedDay = first.firstWeek[1].date;
    await seedRow(movedDay, 'moved', 'Push Day');
    await seedRow(plannedDay, 'planned', 'Pull Day');

    final again = await plan();
    RegeneratePlanDay on(String d) =>
        again.firstWeek.singleWhere((x) => x.date == d);

    expect(on(movedDay).replacing, isFalse,
        reason: 'pre-fix: "replaces" for a workout that had moved away');
    expect(on(plannedDay).replacing, isTrue);
  });

  test(
      'schedule template: a moved day shows no old name and is not replaced; '
      'a planned day shows both', () async {
    await HiveService.instance.workoutBox.put('tmpl_preview', {
      'name': 'Coach Push',
      'exercises': const <Map<String, dynamic>>[],
    });
    final today = nowWall();
    final movedDay = istDateStr(today.add(const Duration(days: 1)));
    final droppedDay = istDateStr(today.add(const Duration(days: 2)));
    final plannedDay = istDateStr(today.add(const Duration(days: 3)));
    final emptyDay = istDateStr(today.add(const Duration(days: 4)));
    await seedRow(movedDay, 'moved', 'Push Day');
    await seedRow(droppedDay, 'dropped', 'Legs Day');
    await seedRow(plannedDay, 'planned', 'Pull Day');

    final result = await ScheduleTemplatePlanner.instance.plan(
      pairs: [
        for (final d in [movedDay, droppedDay, plannedDay, emptyDay])
          (date: d, templateId: 'tmpl_preview'),
      ],
    );
    ScheduleTemplateAssignment on(String d) =>
        result.plan.assignments.singleWhere((x) => x.date == d);

    expect(on(movedDay).willReplace, isFalse,
        reason: 'pre-fix: REPLACES for a workout that had moved away');
    expect(on(movedDay).currentWorkoutName, isNull,
        reason: 'pre-fix: "was: Push Day", the name of a workout that is on '
            'another day');
    expect(on(droppedDay).willReplace, isFalse);
    expect(on(droppedDay).currentWorkoutName, isNull);
    // B-pass C2: not replaced is NOT skipped. The day is still written
    // (d6b9c7), so the preview must not badge it SKIP (DONE).
    expect(on(movedDay).willSkip, isFalse);
    expect(on(droppedDay).willSkip, isFalse);
    expect(on(plannedDay).willSkip, isFalse);
    expect(on(plannedDay).willReplace, isTrue);
    expect(on(plannedDay).currentWorkoutName, 'Pull Day');
    expect(on(emptyDay).willReplace, isFalse);
    expect(result.assignments.map((a) => a.date),
        [movedDay, droppedDay, plannedDay, emptyDay],
        reason: 'all four days are still scheduled (recorded decision d6b9c7)');
  });
}
