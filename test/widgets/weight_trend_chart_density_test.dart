// Weight photo timeline, slice 2a (docs/plans/weight-graph-density.md, D7):
// the real Home WEIGHT TREND card draws weekly / monthly average points, says
// so in a caption, and keeps the header on the latest weigh-in. The bucketing
// rules themselves are pinned by test/contracts/weight_trend_buckets_test.dart.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// [n] consecutive days from [from]; day i weighs w0 + step * i.
List<WeightTrendPoint> _run(DateTime from, int n,
        {double w0 = 80, double step = 0}) =>
    [
      for (var i = 0; i < n; i++)
        WeightTrendPoint(
            date: _d(from.add(Duration(days: i))), weight: w0 + step * i),
    ];

Future<void> _pump(WidgetTester tester, List<WeightTrendPoint> entries) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: WeightTrendChart(entries: entries),
        ),
      ),
    ),
  ));
  await tester.pump();
}

Future<void> _chip(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
}

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

List<FlSpot> _spots(WidgetTester tester) =>
    _data(tester).lineBarsData.single.spots;

final _caption = find.byKey(const Key('weight_trend_caption'));

void main() {
  // 56 days from Mon 12 Oct 2026 to Sun 6 Dec 2026: 8 full weeks. Week k
  // (0-based) weighs 90 - k every day, except the very last day (71.5), so the
  // latest weigh-in differs from the last week's average.
  List<WeightTrendPoint> eightWeeks() => [
        for (var i = 0; i < 56; i++)
          WeightTrendPoint(
              date: _d(DateTime.utc(2026, 10, 12).add(Duration(days: i))),
              weight: i == 55 ? 71.5 : 90.0 - (i ~/ 7)),
      ];

  testWidgets('3M (the starting chip): one point per week, the mean as y, the '
      'caption, and the header still on the latest weigh-in', (tester) async {
    await _pump(tester, eightWeeks());

    expect(_caption, findsOneWidget);
    expect(tester.widget<Text>(_caption).data, 'WEEKLY AVERAGE');
    final spots = _spots(tester);
    expect(spots, hasLength(8));
    expect([for (final s in spots.take(7)) s.y],
        [90, 89, 88, 87, 86, 85, 84]);
    // Last week: six days at 83 and the last day at 71.5.
    expect(spots.last.y, closeTo((83 * 6 + 71.5) / 7, 1e-9));
    // x = each week's last weigh-in day, counted from the first point.
    expect([for (final s in spots) s.x], [0, 7, 14, 21, 28, 35, 42, 49]);
    expect(find.text('71.5'), findsOneWidget,
        reason: 'the header is the latest weigh-in, not an average');
  });

  testWidgets('1M: every weigh-in, no caption', (tester) async {
    await _pump(tester, eightWeeks());
    await _chip(tester, '1M');

    expect(_caption, findsNothing);
    // 30 days back from 6 Dec is 6 Nov: 31 in-window days + the anchor.
    expect(_spots(tester), hasLength(32));
  });

  testWidgets('1Y: one point per month and the monthly caption',
      (tester) async {
    // 1 Jun to 30 Nov 2026, every day: 6 months.
    await _pump(tester, _run(DateTime.utc(2026, 6, 1), 183, step: -0.01));
    await _chip(tester, '1Y');

    expect(tester.widget<Text>(_caption).data, 'MONTHLY AVERAGE');
    expect(_spots(tester), hasLength(6));
  });

  testWidgets('too little data for weekly points: every weigh-in is drawn and '
      'no caption claims an average', (tester) async {
    // 14 days: 2 weeks, under the minimum of 4 averaged points.
    await _pump(tester, _run(DateTime.utc(2026, 11, 23), 14));

    expect(_caption, findsNothing);
    expect(_spots(tester), hasLength(14));
  });

  testWidgets('one weigh-in after a long gap on 3M still draws a line',
      (tester) async {
    await _pump(tester, const [
      WeightTrendPoint(date: '2026-03-01', weight: 82),
      WeightTrendPoint(date: '2026-12-02', weight: 78),
    ]);

    expect(_caption, findsNothing);
    expect(_spots(tester), hasLength(2));
    expect(find.text('Log again to see your trend line'), findsNothing);
  });

  testWidgets('two weigh-ins on the same day and nothing else: the single '
      'point message, not a vertical line', (tester) async {
    await _pump(tester, const [
      WeightTrendPoint(date: '2026-12-02', weight: 80),
      WeightTrendPoint(date: '2026-12-02', weight: 78),
    ]);

    expect(find.byType(LineChart), findsNothing);
    expect(find.text('Log again to see your trend line'), findsOneWidget);
    expect(find.text('78.0 kg'), findsOneWidget);
  });

  testWidgets('the tooltip names the period of the touched point',
      (tester) async {
    await _pump(tester, eightWeeks());
    var data = _data(tester);
    var bar = data.lineBarsData.single;
    var items = data.lineTouchData.touchTooltipData
        .getTooltipItems([LineBarSpot(bar, 0, bar.spots[1])]);
    expect(items.single!.text, 'avg 89.0 kg\nWeek of 19 Oct');

    // A spot that is not one of the bar's points (index -1): value only.
    items = data.lineTouchData.touchTooltipData
        .getTooltipItems([LineBarSpot(bar, 0, const FlSpot(3, 77.25))]);
    expect(items.single!.text, '77.3 kg');

    await _chip(tester, '1M');
    data = _data(tester);
    bar = data.lineBarsData.single;
    items = data.lineTouchData.touchTooltipData
        .getTooltipItems([LineBarSpot(bar, 0, bar.spots.last)]);
    expect(items.single!.text, '71.5 kg\n6 Dec');
  });

  testWidgets('switching between an averaged chip and an every-weigh-in chip '
      'does not change the card height', (tester) async {
    await _pump(tester, eightWeeks());
    final averaged = tester.getSize(find.byType(WeightTrendChart)).height;
    await _chip(tester, '1M');
    expect(_caption, findsNothing);
    expect(tester.getSize(find.byType(WeightTrendChart)).height, averaged);
  });
}
