// AS5a-0 T2 (plan docs/plans/athlete-state-as5a0-last-line-refresh.md): a
// save in the edit-workout-log sheet moves the LAST line's data,
// `lastPerformanceProvider`, to the edited weight. Red while the sheet's
// invalidation batch left that provider out. The other legs (finish, mark
// failure, account change, sign-out, restore):
// test/contracts/last_performance_refresh_behavioral_test.dart.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';

import '../../helpers/hive_test_setup.dart';
import 'log_exercise/card_harness.dart';

final _day = DateTime(2026, 10, 20, 9);
const _bench = 'Bench Press';

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('T2: SAVE CHANGES in the edit sheet moves LAST to the edit',
      (tester) async {
    await ensureHive(tester);
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox.clear();
      await HiveService.instance.exerciseBox
          .put('lib_$_bench', {'name': _bench, 'logging_type': 'weight_reps'});
      final r = await WorkoutWriteService.instance.logExercise(
          date: _day,
          exerciseName: _bench,
          sets: const [ExerciseSet(weightKg: 60, reps: 8)],
          source: WriteSource.activeWorkout);
      expect(r.success, isTrue, reason: r.errorMessage);
    });
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
    addTearDown(c.dispose);
    expect(c.read(lastPerformanceProvider(_bench)).lastWeight, 60);

    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
    ));
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
              body:
                  SingleChildScrollView(child: EditWorkoutLogSheet(date: _day)),
            ))));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(find.byType(TextField).at(0), '70');
    await tapWithRealIo(tester, find.text('SAVE CHANGES'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Workout log updated'), findsOneWidget);
    expect(c.read(lastPerformanceProvider(_bench)).lastWeight, 70);
  });
}
