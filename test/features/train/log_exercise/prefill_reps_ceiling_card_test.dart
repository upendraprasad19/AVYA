// Card-level proof for diagnose 7c3e91: the REAL `_ExerciseCard` fills the reps
// boxes through `prefillReps`, so a stray stored 35 does not reach a plan of 8.
// Field order in a weight_reps row: KG, REPS (set 1 = fields 0 and 1).
//
// MUTATION: put `lastPerf.lastReps.toString()` back in `_initControllers` ->
// the first test fails.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import 'card_harness.dart';

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('a stray last value (35 on a plan of 8) is not prefilled',
      (tester) async {
    await pumpCard(tester,
        seed: ActiveWorkoutData(exercises: [exercise()]),
        logMode: true,
        lastPerf: const LastPerformanceData(lastWeight: 110, lastReps: 35));
    expect(controllerAt(tester, 1).text, '8');
    // The weight prefill is not touched by the reps rule.
    expect(controllerAt(tester, 0).text, '110');
  });

  testWidgets('an ordinary last value (10 on a plan of 8) is prefilled',
      (tester) async {
    await pumpCard(tester,
        seed: ActiveWorkoutData(exercises: [exercise()]),
        logMode: true,
        lastPerf: const LastPerformanceData(lastWeight: 60, lastReps: 10));
    expect(controllerAt(tester, 1).text, '10');
  });
}
