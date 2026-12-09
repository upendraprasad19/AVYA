// Home Today card, right-hand macro column (FUEL / PROTEIN / STEPS).
// Founder 2026-12-09: numbers on one right edge, no unit on the protein target,
// 6 px bars, fuel-only amber over target, FUEL and PROTEIN rows open Nutrition.
// Plan: docs/mockups/2026-12-09-home-macro-column-v1.html (visual, locked).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';

Future<void> _pump(
  WidgetTester tester, {
  double calories = 545,
  double calorieTarget = 2123,
  double protein = 35,
  double proteinTarget = 140,
  int steps = 0,
  double width = 324, // a 360 dp phone minus the 18 dp screen padding
  bool isRestDay = false,
  VoidCallback? onNutritionTap,
  VoidCallback? onStepsTap,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: TodayWorkoutCard(
              workoutName: 'PUSH',
              isRestDay: isRestDay,
              onStart: () {},
              caloriesCurrent: calories,
              caloriesTarget: calorieTarget,
              proteinCurrent: protein,
              proteinTarget: proteinTarget,
              steps: steps,
              onNutritionTap: onNutritionTap,
              onStepsTap: onStepsTap,
            ),
          ),
        ),
      ),
    ),
  );
}

Finder _row(String id) => find.byKey(ValueKey('macro_row_$id'));

/// The drawn number text of a row (the RichText inside the row's FittedBox).
Finder _numberText(String id) => find.descendant(
  of: find.byKey(ValueKey('macro_row_${id}_number')),
  matching: find.byType(RichText),
);

LinearProgressIndicator _bar(WidgetTester tester, String id) =>
    tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: _row(id),
        matching: find.byType(LinearProgressIndicator),
      ),
    );

String _plain(WidgetTester tester, String id) =>
    tester.widget<RichText>(_numberText(id)).text.toPlainText();

void main() {
  testWidgets('the three numbers end on ONE right edge', (tester) async {
    await _pump(tester);
    final edges = [
      for (final id in ['fuel', 'protein', 'steps'])
        tester.getTopRight(_numberText(id)).dx,
    ];
    expect(edges[1], closeTo(edges[0], 0.5), reason: 'protein vs fuel');
    expect(edges[2], closeTo(edges[0], 0.5), reason: 'steps vs fuel');
  });

  testWidgets('right edge holds when the numbers are SHORTER than their slot', (
    tester,
  ) async {
    // A wide card: every number fits its slot with room to spare, which is the
    // case a loose (Flexible) slot packs to the left (a different x per row).
    await _pump(tester, width: 900);
    final edges = [
      for (final id in ['fuel', 'protein', 'steps'])
        tester.getTopRight(_numberText(id)).dx,
    ];
    expect(edges[1], closeTo(edges[0], 0.5), reason: 'protein vs fuel');
    expect(edges[2], closeTo(edges[0], 0.5), reason: 'steps vs fuel');
  });

  testWidgets('the rest-day card is no taller than before the 6 px bars (124)', (
    tester,
  ) async {
    // The macro column's own minimum height is what sets a short card's
    // height (the rest-day hero is shorter than the column). It was 124 with
    // 4 px bars; the first 6 px build made it 128 (reviewer round 1).
    // (At 260 dp the rest-day HERO itself overflows, at the base commit too:
    // not this card's column, so that width is left out.)
    for (final w in [324.0, 420.0]) {
      await _pump(tester, width: w, isRestDay: true);
      // The rest-day hero's "REST DAY" chip overflows in the Ahem test font
      // (every glyph one em wide; the base commit does the same). Not this
      // column: its own overflow is pinned by the non-rest tests above, which
      // run with no exception drained.
      tester.takeException();
      expect(
        tester.getSize(find.byType(TodayWorkoutCard)).height,
        lessThanOrEqualTo(124),
        reason: 'width $w',
      );
    }
  });

  testWidgets('protein target carries no unit; fuel and steps unchanged', (
    tester,
  ) async {
    await _pump(tester);
    expect(_plain(tester, 'fuel'), '545/2123');
    expect(_plain(tester, 'protein'), '35/140');
    expect(_plain(tester, 'steps'), '0/10k');
  });

  testWidgets('every bar is 6 px', (tester) async {
    await _pump(tester);
    for (final id in ['fuel', 'protein', 'steps']) {
      expect(_bar(tester, id).minHeight, 6, reason: id);
    }
  });

  testWidgets('fuel past target is amber; fuel at or under target is gold', (
    tester,
  ) async {
    await _pump(tester, calories: 2400);
    expect(_bar(tester, 'fuel').valueColor!.value, AppColors.warn);
    await _pump(tester, calories: 2123);
    expect(_bar(tester, 'fuel').valueColor!.value, AppColors.accent);
    await _pump(tester, calories: 600);
    expect(_bar(tester, 'fuel').valueColor!.value, AppColors.accent);
  });

  testWidgets('protein past target stays gold; steps never amber', (
    tester,
  ) async {
    await _pump(tester, protein: 190, steps: 14000);
    expect(_bar(tester, 'protein').valueColor!.value, AppColors.accent);
    expect(_bar(tester, 'steps').valueColor!.value, AppColors.accent);
  });

  testWidgets('FUEL and PROTEIN rows open Nutrition; STEPS opens its own sheet', (
    tester,
  ) async {
    var nutrition = 0;
    var steps = 0;
    await _pump(
      tester,
      onNutritionTap: () => nutrition++,
      onStepsTap: () => steps++,
    );
    await tester.tap(_row('fuel'));
    expect([nutrition, steps], [1, 0]);
    await tester.tap(_row('protein'));
    expect([nutrition, steps], [2, 0]);
    await tester.tap(_row('steps'));
    expect([nutrition, steps], [2, 1], reason: 'steps never opens Nutrition');
  });

  testWidgets('no callbacks: rows render and taps do nothing', (tester) async {
    await _pump(tester);
    await tester.tap(_row('fuel'));
    expect(tester.takeException(), isNull);
  });

  test('every Home call site wires BOTH taps (presence only)', () {
    final src = File('lib/features/home/screens/home_screen.dart')
        .readAsStringSync();
    final sites = 'TodayWorkoutCard('.allMatches(src).length;
    expect(sites, greaterThan(0));
    expect(
      "onNutritionTap: () => context.go('/nutrition'),".allMatches(src).length,
      sites,
    );
    expect(
      'onStepsTap: () => showHealthSyncSheet(context),'.allMatches(src).length,
      sites,
    );
  });
}
