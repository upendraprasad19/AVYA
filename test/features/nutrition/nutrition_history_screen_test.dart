// The Nutrition History screen and its entry row (plan
// docs/plans/nutrition-history.md 7.2). The data is built by the pure
// `buildNutritionHistoryData`; the Hive -> series chain is pinned by
// test/contracts/nutrition_history_writer_to_reader_test.dart.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show WeightEntryData;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_history_screen.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/nutrition/widgets/history/history_day_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/history/history_heatmap.dart';
import 'package:icanbefitter/features/nutrition/widgets/history/history_more.dart';
import 'package:icanbefitter/features/nutrition/widgets/history/history_trend_chart.dart';
import 'package:icanbefitter/features/nutrition/widgets/insights_section.dart';
import 'package:icanbefitter/features/nutrition/widgets/weekly_chart_card.dart';
import '../../helpers/large_text.dart';

const _today = '2026-11-25';

String _key(int daysAgo) => dayKeyOf(
    parseDayKey(_today)!.subtract(Duration(days: daysAgo)));

/// [n] days ending today; every day logged with three meals unless [skip].
NutritionHistoryData _data(
  int n, {
  bool targets = true,
  bool Function(int daysAgo)? skip,
  double kcalPerMeal = 650,
}) {
  final rows = <Object?>[
    for (var ago = n - 1; ago >= 0; ago--)
      if (!(skip?.call(ago) ?? false))
        for (final slot in const ['breakfast', 'lunch', 'dinner'])
          {
            'date': _key(ago),
            'meal_type': slot,
            'total_calories': kcalPerMeal,
            'total_protein': 35.0,
            'total_carbs': 70.0,
            'total_fat': 20.0,
            'total_fiber': 8.0,
            'items': [
              {'name': slot == 'lunch' ? 'Dal Rice' : 'Paneer Bhurji',
               'protein': 35, 'calories': kcalPerMeal},
            ],
          },
  ];
  return buildNutritionHistoryData(
    inputs: (
      rows: rows,
      waterByDay: {for (var ago = n - 1; ago >= 1; ago--) _key(ago): 2600},
      trainingDays: {for (var ago = n - 1; ago >= 0; ago -= 2) _key(ago)},
      onboardingDay: n == 0 ? null : _key(n - 1),
      targets: targets
          ? [
              TargetEntry(
                  from: _key(n > 20 ? 20 : 0), calories: 2000, protein: 100,
                  carbs: 250, fat: 60, strategy: 'balanced', atMs: 1),
            ]
          : const [],
    ),
    todayKey: _today,
    waterTargetOf: (_) => 2500,
    weights: [
      for (var ago = n - 1; ago >= 0; ago -= 7)
        WeightEntryData(date: _key(ago), weight: 80 + ago * 0.02),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester,
  NutritionHistoryData data, {
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [nutritionHistoryProvider.overrideWithValue(data)],
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 2400),
          textScaler: TextScaler.linear(textScale),
        ),
        child: const NutritionHistoryScreen(),
      ),
    ),
  ));
  await tester.pump();
}

class _FakeWeekly extends WeeklyNutritionNotifier {
  @override
  WeeklyNutritionData build() => const WeeklyNutritionData();
}

void main() {
  testWidgets('no logs: one empty card and nothing else', (tester) async {
    await _pump(tester, _data(0));
    expect(find.byKey(const Key('history_empty')), findsOneWidget);
    expect(find.byKey(const Key('history_trend')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.3]) {
    for (final n in [1, 10, 400]) {
      testWidgets('$n days at text scale $scale: no overflow', (tester) async {
        await _pump(tester, _data(n), textScale: scale);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('history_since')), findsOneWidget);
        expect(find.byKey(const Key('history_trend')), findsOneWidget);
        expect(find.byKey(const Key('history_heatmap')), findsOneWidget);
      });
    }
  }

  testWidgets('header counts from the first day; today is in progress',
      (tester) async {
    final data = _data(10, skip: (ago) => ago == 3);
    await _pump(tester, data);
    expect(find.text('SUPPLY LOG · SINCE ${_dayLabelUpper(_key(9))}'),
        findsOneWidget);
    expect(find.byKey(const Key('history_day_n')), findsNothing,
        reason: '"Day N" is gone (founder 2026-11-26)');
    expect(find.byKey(const Key('history_logged_30')), findsNothing,
        reason: 'a 10-day history would repeat days logged');
    // Days 0..2 logged (3 ago skipped): a run of 3, today included.
    expect(find.text('Logged 3 days in a row, today included. Best: 6.'),
        findsOneWidget);
    expect(find.descendant(
        of: find.byKey(const Key('history_days_logged')),
        matching: find.text('9')), findsOneWidget);
    // 8 full days of 1,950 kcal; today and the skipped day are not counted.
    expect(find.text('Average 1,950 kcal · 8 days'), findsOneWidget);
    expect(
        find.text('days at your water target · 100% · best run 9 · current 9 '
            '(days in a row at your water target)'),
        findsOneWidget);
  });

  testWidgets('monthly report at 360 dp and text scale 1.3: numbers stay on '
      'one line, a year expands (B-pass P3-1)', (tester) async {
    final data = _data(400);
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
            size: Size(360, 2400), textScaler: TextScaler.linear(1.3)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: HistoryMonthlyReport(
                days: data.days, weights: data.weights, todayKey: _today),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    final kcal = find.text('1,950').first;
    expect(tester.getSize(kcal).height, lessThan(30),
        reason: 'one line, scaled down rather than wrapped');
    expect(find.byKey(const Key('history_year_2025')), findsOneWidget);
    await tester.tap(find.byKey(const Key('history_year_2025')));
    await tester.pump();
    expect(find.byKey(const Key('history_month_2025-10')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('range and metric chips switch the chart', (tester) async {
    await _pump(tester, _data(400));
    expect(find.text('Average 1,950 kcal · 29 days'), findsOneWidget,
        reason: '1M = 30 days, today excluded');
    await tester.ensureVisible(find.byKey(const Key('history_range_All')));
    await tester.tap(find.byKey(const Key('history_range_All')));
    await tester.pump();
    expect(find.text('Average 1,950 kcal · 399 days'), findsOneWidget);
    expect(find.text('Weekly average'), findsOneWidget,
        reason: 'a long range shows weekly bars');
    await tester.ensureVisible(find.byKey(const Key('history_metric_protein')));
    await tester.tap(find.byKey(const Key('history_metric_protein')));
    await tester.pump();
    expect(find.text('Average 105 g · 399 days'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('history_metric_water')));
    await tester.tap(find.byKey(const Key('history_metric_water')));
    await tester.pump();
    expect(find.text("Water is compared with each day's water target."),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('days before the first recorded target are labelled',
      (tester) async {
    await _pump(tester, _data(60));
    await tester.tap(find.byKey(const Key('history_range_3M')));
    await tester.pump();
    expect(
        find.text('Days before ${_dayLabel(_key(20))} use your earliest '
            'recorded target.'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('history_range_1W')));
    await tester.pump();
    expect(find.textContaining('use your earliest recorded target'),
        findsNothing, reason: 'every shown day has its own target');
  });

  testWidgets('no target known: target-based sections hide, the rest shows',
      (tester) async {
    await _pump(tester, _data(30, targets: false));
    expect(find.byKey(const Key('history_hit_calories')), findsNothing);
    expect(find.byKey(const Key('history_hit_protein')), findsNothing);
    expect(find.byKey(const Key('history_hit_water')), findsOneWidget);
    expect(find.text('On target'), findsNothing);
    expect(find.text('Logged'), findsOneWidget);
    expect(find.byKey(const Key('history_macro_split')), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const Key('history_top_foods')), 300,
        scrollable: find.descendant(
            of: find.byKey(const Key('history_list')),
            matching: find.byType(Scrollable)).first);
    expect(find.byKey(const Key('history_top_foods')), findsOneWidget);
    expect(find.byKey(const Key('history_weekday_protein')), findsNothing);
    expect(find.byKey(const Key('history_on_target_compare')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections below their minimum sample are absent', (tester) async {
    await _pump(tester, _data(2));
    // One full day (yesterday); today is in progress.
    expect(find.byKey(const Key('history_patterns')), findsNothing);
    expect(find.byKey(const Key('history_weight_overlay')), findsNothing);
    expect(find.byKey(const Key('history_insights')), findsNothing);
    expect(find.byKey(const Key('history_macro_split')), findsOneWidget);
    expect(find.byKey(const Key('history_hit_calories')), findsOneWidget);
  });

  testWidgets('a full account shows every section', (tester) async {
    await _pump(tester, _data(120, skip: (ago) => ago > 60 && ago % 2 == 0));
    for (final key in const [
      // Screen order: scrollUntilVisible only scrolls down.
      'history_trend', 'history_consistency', 'history_insights',
      'history_hit_rates', 'history_protein_by_meal',
      'history_weekday_protein', 'history_macro_split',
      'history_weight_overlay', 'history_patterns', 'history_top_foods',
      'history_monthly_report',
    ]) {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 300,
          scrollable: find.descendant(
              of: find.byKey(const Key('history_list')),
              matching: find.byType(Scrollable)).first);
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      if (key == 'history_patterns') {
        expect(find.byKey(const Key('history_pattern_weekend')), findsOneWidget);
        expect(find.byKey(const Key('history_pattern_training')),
            findsOneWidget);
        expect(find.byKey(const Key('history_pattern_slots')), findsOneWidget);
      }
    }
    // Top foods folds "Dal Rice" into the Dal family (3cfcc6).
    expect(find.text('Dal'), findsWidgets);
    expect(find.text('Dal Rice'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a bar and a heatmap cell opens that day', (tester) async {
    final data = _data(7);
    await _pump(tester, data);
    await tester.tap(find.byKey(const Key('history_range_1W')));
    await tester.pump();

    // The first of 7 bars is 6 days ago.
    final chart = tester.getRect(find.byKey(const Key('history_trend_chart')));
    await tester.tapAt(Offset(chart.left + chart.width / 14, chart.center.dy));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryDaySheet), findsOneWidget);
    expect(tester.widget<HistoryDaySheet>(find.byType(HistoryDaySheet)).day.date,
        _key(6));
    expect(find.text('1,950 of 2,000 kcal'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryDaySheet), findsNothing);

    // Heatmap: 2026-11-25 is a Wednesday (row 2); the 7 days start on
    // Thursday 19 Nov (column 0, row 3) and today is column 1, row 2.
    const step = kHeatCell + kHeatGap;
    final blocks = monthBlocks(data.days, (_) => 20);
    expect(blocks, hasLength(1));
    const y0 = kHeatLabelRow;
    expect(monthBlockIndexAt(blocks, 5, y0 + step * 3 + 5), 0);
    expect(monthBlockIndexAt(blocks, step + 5, y0 + step * 2 + 5), 6);
    expect(monthBlockIndexAt(blocks, 5, y0 + step * 2 + 5), isNull);
    expect(monthBlockIndexAt(blocks, step + 5, y0 + step * 3 + 5), isNull);
    expect(monthBlockIndexAt(blocks, 5, 4), isNull, reason: 'label row');
    final heat = tester.getRect(find.byKey(const Key('history_heatmap')));
    await tester.tapAt(
        heat.topLeft + const Offset(step * 1 + 5, y0 + step * 2 + 5));
    await tester.pumpAndSettle();
    expect(tester.widget<HistoryDaySheet>(find.byType(HistoryDaySheet)).day.date,
        _today);
    expect(find.text('In progress'), findsOneWidget);
  });

  testWidgets('the heatmap has a text twin and a Low protein legend entry '
      '(B-pass F8)', (tester) async {
    final data = _data(10);
    expect(heatmapSummary(data.days),
        'Consistency, 10 days: 1 in progress, 9 on target');
    await _pump(tester, data);
    expect(find.bySemanticsLabel(heatmapSummary(data.days)), findsOneWidget);
    expect(find.text('Low protein'), findsOneWidget);
  });

  testWidgets('the day sheet lists the meals and marks an assumed target',
      (tester) async {
    final day = _data(60).days.first;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HistoryDaySheet(day: day, meals: const [
          {
            'meal_type': 'Lunch', 'total_calories': 650,
            'items': [{'name': 'Dal Rice'}],
          },
          {'meal_type': 'snack', 'total_calories': 120, 'items': []},
        ]),
      ),
    ));
    expect(find.text('LUNCH'), findsOneWidget);
    expect(find.text('SNACKS'), findsOneWidget);
    expect(find.text('Dal Rice'), findsOneWidget);
    expect(find.textContaining('earliest recorded target is used'),
        findsOneWidget);
    expect(find.text('2,600 of 2,500 ml'), findsOneWidget,
        reason: "the day's own water target");
    expect(tester.takeException(), isNull);
  });

  testWidgets('trend series: daily up to 92 days, weekly above', (tester) async {
    final d92 = _data(92).days, d93 = _data(93).days;
    expect(buildTrendSeries(d92, NutritionMetric.calories, _today)
            .weekly, isFalse);
    final weekly = buildTrendSeries(d93, NutritionMetric.calories, _today);
    expect(weekly.weekly, isTrue);
    expect(weekly.bars.every((b) => !b.counted || b.value == 1950), isTrue);
    final water = buildTrendSeries(d92, NutritionMetric.water, _today);
    expect(water.bars.first.target, 2500);
    expect(water.bars.last.counted, isFalse, reason: 'today');
    final js = journeyStats(d92);
    expect(js.logged, 92);
    expect(js.logged30, 30, reason: 'last 30 days including today');
    expect(js.avgProtein30, 105.0, reason: '29 full days, today excluded');
  });

  test('a weekly water bar has the target of the days it is taken from', () {
    // From a Monday; the training days are the first two of each week.
    final from = DateTime.utc(2026, 6, 1);
    String day(int i) => dayKeyOf(from.add(Duration(days: i)));
    List<TrendBar> bars(Set<int> withWater) => buildTrendSeries(
          judgeDays(
            [
              for (var i = 0; i < 98; i++)
                NutritionDay(
                    date: day(i), waterMl: withWater.contains(i % 7) ? 3500 : 0),
            ],
            (_) => null,
            '2026-12-31',
            waterTargetOf: (d) =>
                parseDayKey(d)!.weekday <= DateTime.tuesday ? 3500 : 3000,
          ),
          NutritionMetric.water,
          '2026-12-31',
        ).bars;
    expect(bars({0, 1}).map((b) => (b.value, b.target)),
        everyElement((3500.0, 3500.0)));
    expect(bars({0, 6}).first.target, 3250);
    // Without water the line goes on, with the whole week's mean.
    final none = bars({});
    expect(none, hasLength(14));
    expect(none.first.counted, isFalse);
    expect(none.first.target, closeTo(22000 / 7, 1e-9));
  });

  testWidgets('the Insights card: history row always visible, weekly cards on '
      'expand, the row opens the screen and back returns', (tester) async {
    // Wide surface: the pre-existing WeeklyChartCard footer needs more room
    // under the test font than under DM Sans.
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: '/nutrition', routes: [
      GoRoute(
        path: '/nutrition',
        builder: (_, __) => const Scaffold(
            body: SingleChildScrollView(child: NutritionInsightsSection())),
        routes: [
          GoRoute(
              path: 'history',
              builder: (_, __) => const NutritionHistoryScreen()),
        ],
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        weeklyNutritionProvider.overrideWith(_FakeWeekly.new),
        nutritionHistoryProvider.overrideWithValue(_data(10)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump();

    expect(find.text('INSIGHTS & TRENDS'), findsOneWidget);
    expect(find.text('SEE FULL HISTORY'), findsOneWidget);
    expect(find.byType(WeeklyChartCard), findsNothing);
    await tester.tap(find.byKey(const Key('insights_header')));
    await tester.pump();
    expect(find.byType(WeeklyChartCard), findsNWidgets(2));
    expect(find.textContaining('THIS WEEK \u2014 CALORIES'), findsOneWidget);
    expect(find.textContaining('THIS WEEK \u2014 PROTEIN'), findsOneWidget);

    await tester.tap(find.byKey(const Key('see_full_history')));
    await tester.pumpAndSettle();
    expect(find.byType(NutritionHistoryScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('history_back')));
    await tester.pumpAndSettle();
    expect(find.byType(NutritionHistoryScreen), findsNothing);
    expect(find.text('SEE FULL HISTORY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'large text on a 320-wide phone: the weekly chart card average and target stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          weeklyNutritionProvider.overrideWith(_FakeWeekly.new),
          nutritionHistoryProvider.overrideWithValue(_data(10)),
        ],
        child: const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(child: NutritionInsightsSection())),
        ),
      ));
      await tester.pump();
      await tester.tap(find.byKey(const Key('insights_header')));
      await tester.pump();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.byType(WeeklyChartCard), findsNWidgets(2));
    expect(find.textContaining('THIS WEEK \u2014 CALORIES'), findsOneWidget);
    expect(textsPastTheEdge(tester), isEmpty);
    // the average and the target do not fit side by side: the target is below
    final avg = find.text('Avg: 0 kcal/day');
    final target = find.textContaining('Target: ').first;
    expect(avg, findsOneWidget);
    expect(tester.getTopLeft(target).dy,
        greaterThanOrEqualTo(tester.getBottomRight(avg).dy - 0.5));
  });

  testWidgets(
      'large text on a 320-wide phone: the MACRO SPLIT week labels stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [nutritionHistoryProvider.overrideWithValue(_data(60))],
        child: const MaterialApp(home: NutritionHistoryScreen()),
      ));
      await tester.pump();
      await tester.scrollUntilVisible(
          find.byKey(const Key('history_macro_split')), 300,
          scrollable: find.descendant(
              of: find.byKey(const Key('history_list')),
              matching: find.byType(Scrollable)).first);
      await tester.pump();
    });
    final mine = reportsIn(reports, ['history_sections.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final card = find.byKey(const Key('history_macro_split'));
    expect(card, findsOneWidget);
    final labels = find.descendant(of: card, matching: find.textContaining('w/c '));
    expect(labels, findsNWidgets(2), reason: 'both week labels are still there');
    for (var i = 0; i < 2; i++) {
      expect(tester.getBottomRight(labels.at(i)).dx, lessThanOrEqualTo(320));
    }
    expect(tester.getBottomRight(card).dx, lessThanOrEqualTo(320));
  });
}

const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _dayLabel(String key) {
  final d = parseDayKey(key)!;
  return '${d.day} ${_m[d.month - 1]}';
}

String _dayLabelUpper(String key) => _dayLabel(key).toUpperCase();
