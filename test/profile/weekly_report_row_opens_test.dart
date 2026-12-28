// The Weekly Report under Profile, REPORTS: a closed row; a tap opens the four
// tiles and the way to the full report (the founder's word of 2026-12-28), read
// anew each time (OI-267: no log tells the tiles' provider of itself).
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/weekly_report_data_provider.dart';
import 'package:icanbefitter/features/profile/widgets/weekly_report_card.dart';

/// What the phone holds today; a test changes it as a logged meal would.
double _today = 0;
int _reads = 0;

class _Series extends WeeklyReportDataNotifier {
  @override
  WeeklyReportSeries build() {
    _reads++;
    return WeeklyReportSeries(
      weight: const [80, 80, 80, 80, 80, 80, 80],
      calories: [2100, 0, 0, 0, 0, 0, _today],
      protein: const [140, 0, 0, 0, 0, 0, 0],
      workouts: const [1, 0, 0, 0, 0, 0, 0],
    );
  }
}

void main() {
  final taps = <String>[];

  Future<void> show(WidgetTester tester,
      {bool isPro = true, int weeks = 3, bool hadFirst = true,
      ValueNotifier<bool>? onScreen}) async {
    _today = 0;
    _reads = 0;
    taps.clear();
    await tester.pumpWidget(ProviderScope(
      overrides: [weeklyReportDataProvider.overrideWith(_Series.new)],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            // As the app's tabs and covered routes do it.
            child: ValueListenableBuilder(
              valueListenable: onScreen ?? ValueNotifier(true),
              builder: (_, on, child) => TickerMode(enabled: on, child: child!),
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

  testWidgets('opened again it shows what was logged in between', (tester) async {
    await show(tester);
    await tapRow(tester);
    // The mean of the days with food, not of seven and not today's.
    expect(find.text('2100'), findsOneWidget);
    expect(find.text('140'), findsOneWidget);
    expect([find.text('KCAL PER DAY'), find.text('G PER DAY')], everyElement(findsOneWidget));
    await tapRow(tester);
    _today = 1850;
    await tapRow(tester);
    expect(find.text('1975'), findsOneWidget);
    expect(find.text('70'), findsOneWidget, reason: 'a day with food and no protein counts');
  });

  testWidgets('left open for another tab, it is read anew on the way back',
      (tester) async {
    final onScreen = ValueNotifier(true);
    addTearDown(onScreen.dispose);
    await show(tester, onScreen: onScreen);
    await tapRow(tester);
    expect(_reads, 1);
    onScreen.value = false;
    await tester.pump();
    _today = 1850;
    onScreen.value = true;
    await tester.pump();
    // Riverpod wakes a paused listener on a timer.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_reads, 2);
    expect(find.text('1975'), findsOneWidget);
    // Awake for good: a second trip reads anew too.
    onScreen.value = false;
    await tester.pump();
    _today = 1900;
    onScreen.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('2000'), findsOneWidget);

    // A closed row reads nothing on the way back.
    await tapRow(tester);
    onScreen.value = false;
    await tester.pump();
    onScreen.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_reads, 3);
  });

  test('per day counts the days with food, whichever of the two was logged', () {
    WeeklyReportSeries week(List<double> kcal, List<double> protein) =>
        WeeklyReportSeries(
            weight: const [0, 0, 0],
            calories: kcal,
            protein: protein,
            workouts: const [0, 0, 0]);
    final shake = week([0, 900, 0], [30, 60, 0]);
    expect(shake.perLoggedDay(shake.protein), 45);
    expect(shake.perLoggedDay(shake.calories), 450);
    final none = week([0, 0, 0], [0, 0, 0]);
    expect(none.perLoggedDay(none.calories), 0);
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
