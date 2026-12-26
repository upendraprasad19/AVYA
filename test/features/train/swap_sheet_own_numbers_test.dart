// OI-762: the real picker hands the picked exercise's own row over, so that a swap to
// another measure can take its sets, reps and rest (`SwapExerciseData.inSlotOf`).
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/widgets/exercise_swap_sheet.dart';

import 'log_exercise/card_harness.dart';

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('a library row and an own one bring their own numbers', (tester) async {
    await ensureHive(tester);
    await tester.runAsync(() async {
      await HiveService.instance.exerciseBox.put('L1', {
        'id': 'L1', 'name': 'Zottman Hold', 'category': 'core', 'logging_type': 'timed',
        'default_sets': 2, 'default_reps': '30-60 sec', 'default_rest_secs': 45,
      });
      await HiveService.instance.customBox.put('custom_exercise_1', {
        'id': 'O1', 'type': 'exercise', 'name': 'Zottman Lean', 'category': 'core', 'logging_type': 'timed',
        'default_sets': 5, 'default_duration_seconds': 20,
      });
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1024, 2400);
    addTearDown(tester.view.reset);
    final picked = <SwapExerciseData>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ExerciseSwapSheet(currentExerciseName: 'Bench Press', onSelect: picked.add)),
    ));
    await tester.pump();
    const slot = ExerciseData(name: 'Bench Press', sets: '4', reps: '8', weight: '60kg', rest: '120s', loggingType: 'weight_reps');
    for (final (name, numbers) in [
      ('Zottman Hold', ['4', '45', '0kg', '45s']),
      ('Zottman Lean', ['4', '20', '0kg', '60s']),
    ]) {
      await tester.enterText(find.byType(TextField).first, name);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(name).last);
      await tester.pump();
      final e = picked.last.inSlotOf(slot);
      expect([e.name, e.sets, e.reps, e.weight, e.rest], [name, ...numbers]);
    }
  });
}
