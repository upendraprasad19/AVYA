// The Weekly Report under Profile, REPORTS: a closed row; a tap opens the four
// tiles and the way to the full report (the founder's word of 2026-12-28). The
// numbers of the food tiles are the averages of `weekOnTarget`. That the series
// follows every log: test/contracts/weekly_report_data_behavioral_test.dart.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart'
    show WeekOnTarget, weekOnTargetProvider;
import 'package:icanbefitter/features/profile/providers/weekly_report_data_provider.dart';
import 'package:icanbefitter/features/profile/widgets/weekly_report_card.dart';

int _reads = 0;

WeekOnTarget _week(int fullDays, double? kcal, double? protein) => (
      daysLogged: fullDays + 1,
      completeDays: fullDays,
      onTarget: 0,
      judged: 0,
      hasTarget: false,
      avgCalories: kcal,
      avgProtein: protein,
    );

class _Series extends WeeklyReportDataNotifier {
  @override
  WeeklyReportSeries build() {
    _reads++;
    return const WeeklyReportSeries(
      weight: [80, 80, 80, 80, 80, 80, 80],
      calories: [2100, 0, 0, 0, 0, 0, 300],
      protein: [140, 0, 0, 0, 0, 0, 0],
      workouts: [1, 0, 0, 0, 0, 0, 0],
    );
  }
}

void main() {
  final taps = <String>[];

  Future<void> show(WidgetTester tester,
      {bool isPro = true, int weeks = 3, bool hadFirst = true,
      WeekOnTarget? week}) async {
    _reads = 0;
    taps.clear();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        weeklyReportDataProvider.overrideWith(_Series.new),
        weekOnTargetProvider.overrideWith((ref) => week),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeeklyReportCard(
              isPro: isPro,
              usageWeeks: weeks,
              hasFirstReport: hadFirst,
              onViewReport: () => taps.add('report'),
              onUpgradeTap: () => taps.add('upgrade'),
            ),
          ),
        ),
      ),
    ));
  }

  Future<void> tapRow(WidgetTester tester) async {
    await tester.tap(find.text('Weekly Report'));
    await tester.pump();
  }

  final full = find.text('VIEW FULL REPORT');

  testWidgets('closed at first and nothing read; a tap opens it, another closes it',
      (tester) async {
    await show(tester);
    expect(find.text('Last 7 days at a glance'), findsOneWidget);
    expect(find.text('CALORIES'), findsNothing);
    expect(full, findsNothing);
    expect(_reads, 0);

    await tapRow(tester);
    for (final tile in ['WEIGHT', 'CALORIES', 'PROTEIN', 'WORKOUTS']) {
      expect(find.text(tile), findsOneWidget, reason: tile);
    }
    expect(taps, isEmpty, reason: 'the row does not leave the screen');
    await tester.tap(full);
    expect(taps, ['report']);

    await tapRow(tester);
    expect(find.text('CALORIES'), findsNothing);
    expect(full, findsNothing);
  });

  testWidgets('the food tiles show the average of the full days and say how many',
      (tester) async {
    await show(tester, week: _week(5, 1974.6, 93.4));
    await tapRow(tester);
    expect(find.text('1975'), findsOneWidget);
    expect(find.text('93'), findsOneWidget);
    expect([find.text('KCAL PER DAY'), find.text('G PER DAY')],
        everyElement(findsOneWidget));
    expect(
        find.text('Calories and protein: average of 5 full days. Today counts once it is over.'),
        findsOneWidget);
    expect(find.text('300'), findsNothing, reason: "not today's number");

    await tester.pumpWidget(const SizedBox());
    await show(tester, week: _week(1, 1800, 90));
    await tapRow(tester);
    expect(find.textContaining('average of 1 full day.'), findsOneWidget);
  });

  testWidgets('without a full day the food tiles show a dash and say what is missing',
      (tester) async {
    for (final week in [null, _week(0, null, null)]) {
      await tester.pumpWidget(const SizedBox());
      await show(tester, week: week);
      await tapRow(tester);
      expect(find.text('—'), findsNWidgets(2));
      expect(find.textContaining('after your first full day'), findsOneWidget);
      expect(find.text('80.0'), findsOneWidget, reason: 'the weight stands');
    }
  });

  testWidgets('before the first week the row has nothing to open', (tester) async {
    await show(tester, weeks: 0);
    expect(find.text('Available after Week 1'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    await tapRow(tester);
    expect(find.text('CALORIES'), findsNothing);
    expect(full, findsNothing);
  });

  testWidgets('the first report is free, the next one is PRO', (tester) async {
    await show(tester, isPro: false, hadFirst: false);
    expect(find.text('PRO'), findsNothing);
    await tapRow(tester);
    await tester.tap(full);
    expect(taps, ['report']);

    await tester.pumpWidget(const SizedBox());
    await show(tester, isPro: false);
    expect(find.text('PRO'), findsOneWidget);
    await tapRow(tester);
    expect(find.text('CALORIES'), findsOneWidget);
    expect(full, findsNothing);
    await tester.tap(find.byType(ElevatedButton).evaluate().isNotEmpty
        ? find.byType(ElevatedButton)
        : find.textContaining(RegExp('UPGRADE FOR REPORTS|PRO INCLUDES', caseSensitive: false)));
    expect(taps, ['upgrade']);
  });
}
