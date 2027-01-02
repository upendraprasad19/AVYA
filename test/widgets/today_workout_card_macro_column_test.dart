// Home Today card, right-hand macro column (FUEL / PROTEIN / STEPS).
// Founder 2026-12-09: numbers on one right edge, no unit on the protein target,
// 6 px bars, fuel-only amber over target, FUEL and PROTEIN rows open Nutrition.
// Plan: docs/mockups/2026-12-09-home-macro-column-v1.html (visual, locked).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';
import '../helpers/large_text.dart';

Future<void> _pump(
  WidgetTester tester, {
  double calories = 545,
  double calorieTarget = 2123,
  double protein = 35,
  double proteinTarget = 140,
  int steps = 0,
  String? stepsNote,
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
              stepsNote: stepsNote,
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

Finder _numberFinder(String id) => find.byKey(ValueKey('macro_row_${id}_number'));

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

  testWidgets('label and number slots keep the 5 : 6 split on every row', (
    tester,
  ) async {
    await _pump(tester);
    for (final id in ['fuel', 'protein', 'steps']) {
      final label = tester.getSize(find.byKey(ValueKey('macro_row_${id}_label')));
      final number = tester.getSize(_numberFinder(id));
      expect(label.width / number.width, closeTo(5 / 6, 0.01), reason: id);
    }
  });

  testWidgets('the card clips a row ripple to its rounded corners', (
    tester,
  ) async {
    await _pump(tester);
    final material = tester.widget<Material>(
      find.ancestor(of: _row('fuel'), matching: find.byType(Material)).first,
    );
    expect(material.clipBehavior, Clip.antiAlias);
  });

  testWidgets('amber follows the ROUNDED calories (the Nutrition tab rounds too)', (
    tester,
  ) async {
    await _pump(tester, calories: 2000.6, calorieTarget: 2000);
    expect(_bar(tester, 'fuel').valueColor!.value, AppColors.warn,
        reason: '2000.6 shows as 2001, over 2000');
    await _pump(tester, calories: 2000.4, calorieTarget: 2000);
    expect(_bar(tester, 'fuel').valueColor!.value, AppColors.accent,
        reason: '2000.4 shows as 2000, not over');
  });

  testWidgets('a screen reader hears words, a button and a hint, not glyphs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, onNutritionTap: () {}, onStepsTap: () {});
    SemanticsData of(String id) =>
        tester.getSemantics(_row(id)).getSemanticsData();
    final fuel = of('fuel');
    expect(fuel.label, 'Fuel, 545 of 2123 kilocalories');
    expect(fuel.hint, 'Opens Nutrition');
    expect(fuel.flagsCollection.isButton, isTrue);
    expect(fuel.hasAction(SemanticsAction.tap), isTrue);
    expect(of('protein').label, 'Protein, 35 of 140 grams');
    final steps = of('steps');
    expect(steps.label, 'Steps, 0 of 10000');
    expect(steps.hint, 'Opens health sync settings');
    expect(steps.hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('a row with no callback is named but is not a button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final d = tester.getSemantics(_row('fuel')).getSemanticsData();
    expect(d.label, 'Fuel, 545 of 2123 kilocalories');
    expect(d.flagsCollection.isButton, isFalse);
    expect(d.hasAction(SemanticsAction.tap), isFalse);
    expect(d.hint, isEmpty);
    handle.dispose();
  });

  testWidgets('protein target carries no unit; fuel and steps unchanged', (
    tester,
  ) async {
    await _pump(tester);
    expect(_plain(tester, 'fuel'), '545/2123');
    expect(_plain(tester, 'protein'), '35/140');
    expect(_plain(tester, 'steps'), '0/10k');
  });

  // OI-776: after a new install step sync is off, and the row said "0/10k".
  test('without step sync the row says so, never a day without a step', () {
    expect(stepsTileNote(steps: 0, syncOn: false, web: false), 'CONNECT');
    expect(stepsTileNote(steps: 0, syncOn: false, web: true), 'APP ONLY');
    expect(stepsTileNote(steps: 0, syncOn: true, web: false), isNull);
    expect(stepsTileNote(steps: 812, syncOn: false, web: true), isNull,
        reason: 'steps the phone sent are shown in the browser too');
  });

  testWidgets('the note stands in place of the count, inside its slot', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await _pump(tester, stepsNote: 'CONNECT', onStepsTap: () => taps++);
    expect(_plain(tester, 'steps'), 'CONNECT');
    expect(_bar(tester, 'steps').value, 0);
    expect(tester.getSemantics(_row('steps')).getSemanticsData().label,
        'Steps, not connected');
    expect(tester.getTopRight(_numberText('steps')).dx,
        closeTo(tester.getTopRight(_numberText('fuel')).dx, 0.5));
    await tester.tap(_row('steps'));
    expect(taps, 1);
    handle.dispose();
  });

  test('Home asks for the note on each of its three cards', () {
    final home =
        File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    expect('stepsNote: stepsNote,'.allMatches(home).length,
        'TodayWorkoutCard('.allMatches(home).length);
    expect(home, contains('biometricProvider.select((b) => b.isSyncEnabled)'));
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

  testWidgets(
      'large text on a 320-wide phone: REST DAY stays inside the card (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await _pump(tester, isRestDay: true, width: 284);
    });
    expect(reports, isEmpty);
    final label = find.text('REST DAY');
    expect(label, findsOneWidget);
    expect(tester.getBottomRight(label).dx, lessThanOrEqualTo(284));
  });
}
