// OI-538 Landing 4c (founder decision 3, 2026-12-01): the Reports screen's
// "Nutrition on target" = on-target days over judged days, by the Nutrition
// History rule, over the last seven IST days. Was "days logged / 7".
//
// BEHAVIOURAL, pure: `weekOnTarget` over hand-built rows (the same row shape
// `NutritionWriteService.logMeal` writes; `countedRow` is the History screen's
// own predicate), then the two cards pumped with plain values. No Hive, so the
// GoogleFonts path_provider trap (root CLAUDE.md §4.9) does not arise.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/profile/widgets/nutrition_on_target_card.dart';

const _today = '2026-12-02';

Map<String, dynamic> _meal(String date, double kcal, double protein,
        {String slot = 'lunch'}) =>
    {
      'date': date,
      'meal_type': slot,
      'total_calories': kcal,
      'total_protein': protein,
      'total_carbs': 100.0,
      'total_fat': 40.0,
      'total_fiber': 5.0,
    };

TargetEntry _target(String from, int kcal, int protein) => TargetEntry(
    from: from,
    calories: kcal,
    protein: protein,
    carbs: 200,
    fat: 60,
    strategy: 'balanced',
    atMs: 1);

NutritionHistoryInputs _inputs(List<Object?> rows, List<TargetEntry> targets) =>
    (
      rows: rows,
      waterByDay: const <String, int>{},
      trainingDays: const <String>{},
      onboardingDay: null,
      targets: targets,
    );

Future<void> _pump(WidgetTester tester, Widget w) => tester.pumpWidget(
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));

String _headline(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('nutrition_on_target_headline')))
    .data!;

void main() {
  group('weekOnTarget: the History rule over the last seven IST days', () {
    test('on target over judged; a partial day, today and the day before the window are never judged', () {
      final w = weekOnTarget(
          _inputs([
            _meal('2026-11-25', 2000, 150), // the day before the window: never counted
            _meal('2026-11-26', 2000, 150), // on target
            _meal('2026-11-27', 2100, 120), // in band, protein 80 % -> low protein (judged, not on target)
            _meal('2026-11-28', 400, 30), // partial (< 25 % of 2000): not judged
            _meal('2026-11-29', 2300, 150), // over
            _meal('2026-12-01', 900, 70, slot: 'breakfast'),
            _meal('2026-12-01', 1000, 70, slot: 'dinner'), // 1900 / 140: on target
            _meal(_today, 2000, 150), // today: never judged
            {..._meal('2026-11-30', 2000, 150), 'is_saved_meal': true}, // a saved meal template: never a day
          ], [
            _target('2026-11-01', 2000, 150)
          ]),
          _today);
      expect(w.daysLogged, 6);
      expect(w.completeDays, 4);
      expect(w.judged, 4);
      expect(w.onTarget, 2);
      expect(w.hasTarget, isTrue);
      // The averages are over the same four days, as the weekly AI report's.
      expect(w.avgCalories, (2000 + 2100 + 2300 + 1900) / 4);
      expect(w.avgProtein, (150 + 120 + 150 + 140) / 4);
    });

    test('each day is judged against the target in force on that day', () {
      final w = weekOnTarget(
          _inputs([
            _meal('2026-11-27', 2500, 120), // on target against 2500
            _meal('2026-11-30', 2500, 140), // over against 1800
          ], [
            _target('2026-11-01', 2500, 120),
            _target('2026-11-29', 1800, 140),
          ]),
          _today);
      expect((w.onTarget, w.judged), (1, 2));
    });

    test('no target: complete days counted, nothing judged, hasTarget false; a zero target judges nothing', () {
      for (final targets in [
        const <TargetEntry>[],
        [_target('2026-11-01', 0, 0)],
      ]) {
        final w = weekOnTarget(
            _inputs([_meal('2026-11-27', 1500, 90), _meal('2026-11-28', 250, 10)], targets),
            _today);
        expect(w.completeDays, 1, reason: '250 kcal is under the 300 kcal floor');
        expect((w.onTarget, w.judged, w.hasTarget), (0, 0, false));
      }
    });

    test('a zero target from mid-window: earlier days judged, later ones not, hasTarget still true (hermes 4c)', () {
      final w = weekOnTarget(
          _inputs([_meal('2026-11-27', 2000, 150), _meal('2026-11-30', 2000, 150)],
              [_target('2026-11-01', 2000, 150), _target('2026-11-29', 0, 0)]),
          _today);
      expect((w.onTarget, w.judged, w.completeDays, w.hasTarget), (1, 1, 2, true));
    });

    test('a day before the first recorded target is judged against that first one (as History does)', () {
      final w = weekOnTarget(
          _inputs([_meal('2026-11-27', 2000, 150)], [_target('2026-11-30', 2000, 150)]),
          _today);
      expect((w.onTarget, w.judged), (1, 1));
    });

    test('an unreadable today key reads nothing', () {
      final w = weekOnTarget(_inputs([_meal('2026-11-27', 2000, 150)], const []), 'x');
      expect((w.daysLogged, w.judged), (0, 0));
      expect((w.avgCalories, w.avgProtein), (null, null));
    });

    test('dayTargetFor: the History screen and the Reports card share it', () {
      final entries = [_target('2026-11-01', 2000, 150)];
      final t = dayTargetFor('2026-11-27', entries)!;
      expect((t.calories, t.protein, t.assumed), (2000.0, 150.0, false));
      expect(dayTargetFor('2026-10-01', entries)!.assumed, isTrue);
      expect(dayTargetFor('2026-11-27', const []), isNull);
      expect(dayTargetFor('2026-11-27', [_target('2026-11-01', 0, 150)]), isNull);
    });
  });

  group('NutritionOnTargetCard (the app\'s own count)', () {
    testWidgets('judged days: N/M full days on target, the bar, days logged', (tester) async {
      await _pump(
          tester,
          const NutritionOnTargetCard(
              daysLogged: 6, onTarget: 2, judged: 4, hasTarget: true));
      expect(find.text(kNutritionOnTargetTitle), findsOneWidget);
      expect(_headline(tester), '2/4');
      expect(find.text('full days on target'), findsOneWidget);
      expect(find.text('6 days logged in the last 7'), findsOneWidget);
      expect(find.byKey(const ValueKey('nutrition_on_target_bar')), findsOneWidget);
      expect(find.textContaining('Compliance'), findsNothing);
    });

    testWidgets('nothing judged with a target: "Not judged yet", no bar, never 0/0', (tester) async {
      await _pump(
          tester,
          const NutritionOnTargetCard(
              daysLogged: 1, onTarget: 0, judged: 0, hasTarget: true));
      expect(_headline(tester), kNotJudgedYet);
      expect(find.text('0/0'), findsNothing);
      expect(find.byKey(const ValueKey('nutrition_on_target_bar')), findsNothing);
      expect(find.text('1 day logged in the last 7'), findsOneWidget);
    });

    testWidgets('no target: "Not set"', (tester) async {
      await _pump(
          tester,
          const NutritionOnTargetCard(
              daysLogged: 3, onTarget: 0, judged: 0, hasTarget: false));
      expect(_headline(tester), kNoTargetSet);
      expect(find.textContaining('Set a calorie target'), findsOneWidget);
    });

    testWidgets('the colour follows the share: 70 % ok, 40 % warn, below bad', (tester) async {
      expect(onTargetShareColor(0.7), isNot(onTargetShareColor(0.69)));
      expect(onTargetShareColor(0.4), isNot(onTargetShareColor(0.39)));
      expect(onTargetShareColor(0.69), onTargetShareColor(0.4));
    });
  });

  group('NutritionOnTargetGauge (the weekly report\'s figures)', () {
    testWidgets('a 4c report: the percent, judged days, averages on full days, days logged', (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': 50,
            'nutrition_summary': {
              'days_logged': 6,
              'complete_days': 4,
              'avg_calories': 2075,
              'avg_protein': 140,
              'calorie_target': 2000,
              'protein_target': 150,
              'on_target_days': 2,
              'judged_days': 4,
            },
          }));
      expect(_headline(tester), '50%');
      expect(find.text('2 days on target of 4 judged'), findsOneWidget);
      expect(find.text('2075 / 2000 kcal avg on full days'), findsOneWidget);
      expect(find.text('140g / 150g protein avg on full days'), findsOneWidget);
      expect(find.text('6/7 days logged'), findsOneWidget);
      expect(find.byKey(const ValueKey('nutrition_on_target_bar')), findsOneWidget);
    });

    testWidgets('null percent and nulls: "Not judged yet", no "null", no 0, no bar', (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': null,
            'nutrition_summary': {
              'days_logged': 1,
              'complete_days': 0,
              'avg_calories': null,
              'avg_protein': null,
              'calorie_target': null,
              'protein_target': null,
              'on_target_days': null,
              'judged_days': null,
            },
          }));
      expect(_headline(tester), kNotJudgedYet);
      expect(find.textContaining('null'), findsNothing);
      expect(find.text('0%'), findsNothing);
      expect(find.byKey(const ValueKey('nutrition_on_target_bar')), findsNothing);
      expect(find.text('1/7 days logged'), findsOneWidget);
    });

    testWidgets('averages with no target print the average alone', (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': null,
            'nutrition_summary': {'days_logged': 3, 'complete_days': 2, 'avg_calories': 1500, 'avg_protein': 90},
          }));
      expect(find.text('1500 kcal avg on full days'), findsOneWidget);
      expect(find.text('90g protein avg on full days'), findsOneWidget);
    });

    testWidgets('a report from before 4c (no complete_days) is labelled by its own rule, never "of judged days"',
        (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': 71,
            'nutrition_summary': {'days_logged': 5, 'avg_calories': 1900, 'calorie_target': 2000},
          }));
      expect(_headline(tester), '71%');
      expect(find.text('of logged days (earlier rule)'), findsOneWidget);
      expect(find.textContaining('judged'), findsNothing);
      expect(find.text('1900 / 2000 kcal avg on logged days'), findsOneWidget);
      expect(find.textContaining('full days'), findsNothing);
      // With no summary at all, the same.
      await _pump(tester, NutritionOnTargetGauge.fromReport({'compliance_percent': 71}));
      expect(find.text('of logged days (earlier rule)'), findsOneWidget);
    });

    testWidgets('a failed food-log read is "Not available", never "Not judged yet" (B-pass seat B F5)', (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': null,
            'nutrition_summary': {'days_logged': null, 'complete_days': null, 'avg_calories': null},
          }));
      expect(_headline(tester), kNotAvailable);
      expect(find.text('The food log could not be read for this report.'), findsOneWidget);
      expect(find.text(kNotJudgedYet), findsNothing);
      expect(find.byKey(const ValueKey('nutrition_on_target_bar')), findsNothing);
    });

    testWidgets('a failed target read is "Not available" and says the targets could not be read', (tester) async {
      await _pump(
          tester,
          NutritionOnTargetGauge.fromReport({
            'compliance_percent': null,
            'nutrition_summary': {'days_logged': 4, 'complete_days': null},
          }));
      expect(_headline(tester), kNotAvailable);
      expect(find.text('Your targets could not be read for this report.'), findsOneWidget);
      expect(find.text('4/7 days logged'), findsOneWidget);
    });
  });
}
