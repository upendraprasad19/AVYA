// number-field 3c-2c (diagnose 5c9e1a), the edit-workout-log sheet as the
// user sees it: every number box is the shared field (refused, never cut;
// Next along a set row, Done on its last box), and a refused row keeps the
// sheet open with the reason instead of "Workout log updated". The update
// map's pure legs: test/contracts/edit_log_number_boxes_behavioral_test.dart.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';

import '../../helpers/hive_test_setup.dart';
import 'log_exercise/card_harness.dart';

final _day = DateTime(2026, 10, 20, 9);

Future<void> _seed(WidgetTester tester, String name, String type,
        List<ExerciseSet> sets) =>
    _seedAll(tester, [(name, type, sets)]);

Future<void> _seedAll(WidgetTester tester,
        List<(String, String, List<ExerciseSet>)> rows) =>
    tester.runAsync(() async {
      await HiveService.instance.workoutBox.clear();
      for (final (name, type, sets) in rows) {
        await HiveService.instance.exerciseBox
            .put('lib_$name', {'name': name, 'logging_type': type});
        final r = await WorkoutWriteService.instance.logExercise(
            date: _day,
            exerciseName: name,
            sets: sets,
            source: WriteSource.activeWorkout);
        expect(r.success, isTrue, reason: r.errorMessage);
      }
    });

Future<void> _pumpSheet(WidgetTester tester) async {
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWithValue(kTestUserId),
  ]);
  addTearDown(c.dispose);
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
  ));
  unawaited(nav.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
            body: SingleChildScrollView(child: EditWorkoutLogSheet(date: _day)),
          ))));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Finder get _boxes => find.byType(TextField);
TextField _box(WidgetTester tester, int i) =>
    tester.widget<TextField>(_boxes.at(i));

Map _stored(String name) => HiveService.instance.workoutBox
    .get(WorkoutWriteService.exlogKey(_day, name)) as Map;

const _bench = [
  ExerciseSet(weightKg: 60, reps: 8),
  ExerciseSet(weightKg: 62.5, reps: 6),
];

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('KG takes 2 decimals and REPS 2 digits, refused never cut; '
      'Next from KG, Done on REPS', (tester) async {
    await ensureHive(tester);
    await _seed(tester, 'Bench Press', 'weight_reps', _bench);
    await _pumpSheet(tester);
    expect(_box(tester, 0).controller!.text, '60');
    await tester.enterText(_boxes.at(0), '62.25');
    await tester.enterText(_boxes.at(0), '62.255');
    expect(_box(tester, 0).controller!.text, '62.25');
    await tester.enterText(_boxes.at(1), '12');
    await tester.enterText(_boxes.at(1), '120');
    expect(_box(tester, 1).controller!.text, '12');
    expect(_box(tester, 0).textInputAction, TextInputAction.next);
    expect(_box(tester, 1).textInputAction, TextInputAction.done);
    expect(_box(tester, 2).textInputAction, TextInputAction.next);
    expect(_box(tester, 3).textInputAction, TextInputAction.done);
  });

  testWidgets("a lone '.' keeps the sheet open with the reason and saves "
      'nothing', (tester) async {
    await ensureHive(tester);
    await _seed(tester, 'Bench Press', 'weight_reps', _bench);
    await _pumpSheet(tester);
    await tester.enterText(_boxes.at(0), '.');
    await tapWithRealIo(tester, find.text('SAVE CHANGES'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Workout log updated'), findsNothing);
    expect(find.text('Not saved. $kNumberUnreadableMessage'), findsOneWidget);
    expect(find.text('SAVE CHANGES'), findsOneWidget,
        reason: 'the sheet stays open');
    final sets = _stored('Bench Press')['sets'] as List;
    expect((sets.first as Map)['weight_kg'], 60, reason: 'nothing written');
  });

  testWidgets('reps 61 keeps the sheet open with the live sentence',
      (tester) async {
    await ensureHive(tester);
    await _seed(tester, 'Bench Press', 'weight_reps', _bench);
    await _pumpSheet(tester);
    await tester.enterText(_boxes.at(1), '61');
    await tapWithRealIo(tester, find.text('SAVE CHANGES'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Workout log updated'), findsNothing);
    expect(find.text('Not saved. $kRepsTooHighMessage'), findsOneWidget);
    final sets = _stored('Bench Press')['sets'] as List;
    expect((sets.first as Map)['reps'], 8);
  });

  testWidgets('B-pass P2-1: one row refused for reps 61 and another saved: '
      'the partial line names the reps reason', (tester) async {
    await ensureHive(tester);
    await _seedAll(tester, [
      ('Bench Press', 'weight_reps', [const ExerciseSet(weightKg: 60, reps: 8)]),
      ('Pull Up', 'bodyweight_reps', [const ExerciseSet(weightKg: 0, reps: 10)]),
    ]);
    await _pumpSheet(tester);
    final benchReps = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '8');
    final pullReps = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '10');
    await tester.enterText(benchReps, '61');
    await tester.enterText(pullReps, '12');
    await tapWithRealIo(tester, find.text('SAVE CHANGES'));
    await tester.pump(const Duration(seconds: 1));
    expect(
        find.text(partialSaveCopy(['Bench Press'],
            firstCode: kRepsAboveMaxCode,
            repsTooHighMessage: kRepsTooHighMessage)),
        findsOneWidget);
    expect(_stored('Pull Up')['reps_completed'], 12);
    expect(((_stored('Bench Press')['sets'] as List).first as Map)['reps'], 8);
  });
}
