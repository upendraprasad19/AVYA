// OI-715: the number and the unit of a WeeklyReportCard tile (a five-digit
// calorie figure) with large system text on a 320-wide phone.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart'
    show weekOnTargetProvider;
import 'package:icanbefitter/features/profile/providers/weekly_report_data_provider.dart';
import 'package:icanbefitter/features/profile/widgets/weekly_report_card.dart';

import '../helpers/large_text.dart';

class _Series extends WeeklyReportDataNotifier {
  @override
  WeeklyReportSeries build() => const WeeklyReportSeries(
        weight: [80.5, 80.4, 80.2, 80.3, 80.1, 80.0, 79.9],
        calories: [12345, 0, 0, 0, 0, 0, 0],
        protein: [140, 0, 0, 0, 0, 0, 0],
        workouts: [1, 0, 1, 1, 0, 1, 0],
      );
}

void main() {
  testWidgets(
      'large text on a 320-wide phone: a tile number and its unit stay inside the tile, a label on one line',
      (tester) async {
    for (final scale in [1.3, 2.0]) {
      useLargeTextPhone(tester, textScale: scale);
      final reports = await collectOverflows(() async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            weeklyReportDataProvider.overrideWith(_Series.new),
            weekOnTargetProvider.overrideWithValue((
              daysLogged: 1,
              completeDays: 1,
              onTarget: 0,
              judged: 0,
              hasTarget: false,
              avgCalories: 12345,
              avgProtein: 140,
            )),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WeeklyReportCard(
                  isPro: true,
                  usageWeeks: 3,
                  hasFirstReport: true,
                  onViewReport: () {},
                  onUpgradeTap: () {},
                ),
              ),
            ),
          ),
        ));
        await tester.pump();
        await tester.tap(find.text('Weekly Report'));
        await tester.pump();
      });
      final mine = reportsIn(reports, ['weekly_report_card.dart']);
      expect(mine, isEmpty, reason: mine.join('\n'));
      final number = find.text('12345');
      final unit = find.text('KCAL');
      expect(number, findsOneWidget, reason: 'the number is still there');
      expect(unit, findsOneWidget, reason: 'the unit is still there');
      expect(tester.getBottomRight(unit).dx, lessThanOrEqualTo(320));
      final tile = tester.getRect(find.ancestor(
          of: number,
          matching: find.byWidgetPredicate((w) =>
              w is Container && w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).border != null)).first);
      expect(tester.getBottomRight(number).dx, lessThanOrEqualTo(tile.right));
      expect(tester.getBottomRight(unit).dx, lessThanOrEqualTo(tile.right));
      expect(tester.getTopLeft(number).dx, greaterThanOrEqualTo(tile.left));
      expect(textsPastTheEdge(tester), isEmpty);
      // One line each: no word is broken in the middle.
      final one = tester.getSize(find.text('WEIGHT')).height;
      for (final label in ['AVG CALORIES', 'AVG PROTEIN', 'WORKOUTS']) {
        expect(tester.getSize(find.text(label)).height, one, reason: '$label at $scale');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
