// OI-715: the two stat chips (calories, protein) of the plan reveal card wrap
// onto two lines on a narrow phone with large system text.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/screens/plan_generation_screen.dart';

import '../helpers/large_text.dart';

void main() {
  testWidgets(
      'large text on a 320-wide phone: the plan chips stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: PlanGenerationScreen(
          phase: null,
          daysPerWeek: 4,
          dailyCalories: 2450,
          proteinGrams: 165,
        ),
      ));
      // six steps of 600 ms, 400 ms, then the reveal (600 ms)
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
    });
    final mine = reportsIn(reports, ['plan_generation_screen']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final kcal = find.textContaining('2450 kcal');
    final protein = find.textContaining('165g protein');
    expect(kcal, findsOneWidget, reason: 'the calories are still there');
    expect(protein, findsOneWidget, reason: 'the protein is still there');
    expect(tester.getBottomRight(kcal).dx, lessThanOrEqualTo(320));
    expect(tester.getBottomRight(protein).dx, lessThanOrEqualTo(320));
    // each chip sits whole inside the card, never past the 24-point margin
    final k = tester.getRect(find.ancestor(
        of: kcal, matching: find.byType(Container)).first);
    final p = tester.getRect(find.ancestor(
        of: protein, matching: find.byType(Container)).first);
    expect(k.right, lessThanOrEqualTo(320 - 24));
    expect(p.right, lessThanOrEqualTo(320 - 24));
    await tester.pumpWidget(const SizedBox());
  });
}
