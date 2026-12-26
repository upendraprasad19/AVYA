// OI-731: the arrow beside a logged set of an assisted lift. Fewer kilos are the
// harder set, so down is green and up is red; the prefill keeps the last help on
// a reduced day.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import 'card_harness.dart';

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  Future<Color?> arrow(
      WidgetTester tester, String name, String kg, String icon,
      {double cut = 1}) async {
    await tester.pumpWidget(const SizedBox()); // a new card, not a rebuilt one
    await pumpCard(tester,
        logMode: true,
        lastPerf: const LastPerformanceData(lastWeight: 40, lastReps: 8),
        seed: ActiveWorkoutData(
            exercises: [exercise(name: name, sets: '1')],
            checkedSets: const {'0-0': true},
            sessionDetrainingFactor: cut,
            setInputValues: {
              '0-0': SetInputValues(weight: double.parse(kg), reps: 8)
            }));
    final found = find.text(icon);
    expect(found, findsOneWidget, reason: '$name at $kg');
    return tester.widget<Text>(found).style?.color;
  }

  testWidgets('less help is green, more is red; a normal lift as before',
      (tester) async {
    expect(await arrow(tester, 'Assisted Pull Up', '35', '↓'), AppColors.ok);
    expect(await arrow(tester, 'Assisted Pull Up', '45', '↑'), AppColors.bad);
    expect(await arrow(tester, 'Assisted Pull Up', '40', '→'), AppColors.warn);
    expect(await arrow(tester, 'Bench Press', '35', '↓'), AppColors.bad);
    expect(await arrow(tester, 'Bench Press', '45', '↑'), AppColors.ok);
  });

  testWidgets('a reduced day: the arrow measures against the same number',
      (tester) async {
    expect(await arrow(tester, 'Assisted Pull Up', '40', '→', cut: 0.9),
        AppColors.warn);
    expect(await arrow(tester, 'Bench Press', '36', '→', cut: 0.9),
        AppColors.warn);
  });

  testWidgets('a reduced day: the last help stays in the box', (tester) async {
    for (final (name, kg) in [('Assisted Pull Up', '40'), ('Bench Press', '36')]) {
      await tester.pumpWidget(const SizedBox());
      await pumpCard(tester,
          logMode: true,
          lastPerf: const LastPerformanceData(lastWeight: 40, lastReps: 8),
          seed: ActiveWorkoutData(
              exercises: [exercise(name: name, sets: '1')],
              sessionDetrainingFactor: 0.9));
      expect(controllerAt(tester, 0).text, kg);
    }
  });
}
