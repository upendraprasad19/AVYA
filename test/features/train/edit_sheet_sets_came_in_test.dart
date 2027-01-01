// OI-393 (diagnose f3b8a2): sets of another device come into a log while the edit
// sheet is open. Saving the sheet's list would delete them; it says so instead.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';

import '../../helpers/hive_test_setup.dart';
import 'log_exercise/card_harness.dart';

final _day = DateTime(2026, 10, 20, 9);

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('sets came in since the sheet opened: not saved, and said', (tester) async {
    await ensureHive(tester);
    final key = WorkoutWriteService.exlogKey(_day, 'Bench Press');
    Map row() => HiveService.instance.workoutBox.get(key) as Map;
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox.clear();
      final r = await WorkoutWriteService.instance.logExercise(
          date: _day,
          exerciseName: 'Bench Press',
          sets: const [ExerciseSet(weightKg: 60, reps: 5)],
          source: WriteSource.activeWorkout);
      expect(r.success, isTrue, reason: r.errorMessage);
    });
    final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: EditWorkoutLogSheet(date: _day)))),
    ));
    await tester.pump(const Duration(seconds: 1));

    Future<void> save() async {
      await tester.runAsync(() async {
        await tester.tap(find.text('SAVE CHANGES'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.runAsync(() => WorkoutWriteService.instance.addCloudSets(key, [
          {'weight_kg': 70, 'reps': 6},
        ]));
    expect(row()['set_number'], 2);
    await save();
    expect(find.text('Not saved. $kSetsChangedMessage'), findsOneWidget);
    expect(row()['set_number'], 2);
    expect(row()['edited_at'], isNull);
  });

  testWidgets('a row that was saved with another number of sets saves again', (tester) async {
    await ensureHive(tester);
    final bench = WorkoutWriteService.exlogKey(_day, 'Bench Press');
    final squat = WorkoutWriteService.exlogKey(_day, 'Squat');
    final run = WorkoutWriteService.exlogKey(_day, 'Treadmill Run');
    final box = HiveService.instance.workoutBox;
    await tester.runAsync(() async {
      await box.clear();
      await WorkoutWriteService.instance.logExercise(
          date: _day,
          exerciseName: 'Bench Press',
          sets: const [ExerciseSet(weightKg: 60, reps: 5)],
          source: WriteSource.activeWorkout);
      // An old log: totals, no list of sets.
      await box.put(squat, {
        'id': squat,
        'exercise_name': 'Squat',
        'date': '2026-10-20',
        'logging_type': 'weight_reps',
        'set_number': 2,
        'reps_completed': 19,
        'weight_kg': 87.0,
      });
      await WorkoutWriteService.instance.addToExlogIndex(box, '2026-10-20', squat);
      // Its count says more than its list: the save stores the list's.
      await box.put(run, {
        'id': run,
        'exercise_name': 'Treadmill Run',
        'date': '2026-10-20',
        'logging_type': 'cardio',
        'set_number': 3,
        'sets': [
          {'weight_kg': 0.0, 'reps': 0, 'duration_sec': 600, 'distance_km': 2.5},
        ],
      });
      await WorkoutWriteService.instance.addToExlogIndex(box, '2026-10-20', run);
    });
    final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: EditWorkoutLogSheet(date: _day)))),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.widgetWithText(TextField, '2'), '3');
    // Bench Press keeps the sheet open: sets came in.
    await tester.runAsync(() => WorkoutWriteService.instance.addCloudSets(bench, [
          {'weight_kg': 70, 'reps': 6},
        ]));
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() async {
        await tester.tap(find.text('SAVE CHANGES'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Partly saved. Not saved: Bench Press. $kSetsChangedMessage'), findsOneWidget, reason: 'save $i');
      expect((box.get(squat) as Map)['set_number'], 3);
      expect((box.get(run) as Map)['set_number'], 1);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
