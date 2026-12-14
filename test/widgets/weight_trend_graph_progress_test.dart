// The shared weight graph with the photo viewer's goal drawing (OI-659): the
// start line, the filled progress and the "to go" text exist only with
// `progress`; without it the graph is what Home and Reports draw.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';

List<WeightTrendDayPoint> _days(List<double> kgs) => [
      for (var i = 0; i < kgs.length; i++)
        WeightTrendDayPoint(
            day: DateTime.utc(2026, 12, 1).add(Duration(days: i)),
            weight: kgs[i]),
    ];

Future<void> _pump(WidgetTester tester, List<double> kgs,
    {double target = 0,
    WeightTrendProgress? progress,
    // Every case here is the photo viewer's drawing, which keeps the goal
    // on the axis (founder 2026-12-14); Home's cases pass false.
    bool goalInRange = true}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          height: 260,
          child: WeightTrendGraph(
            days: _days(kgs),
            markers: const [],
            target: target,
            progress: progress,
            goalInRange: goalInRange,
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
}

final _underlay = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is WeightTrendUnderlayPainter);

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

WeightTrendUnderlayPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_underlay).painter! as WeightTrendUnderlayPainter;

void main() {
  testWidgets('without progress: no start line, the gold area under the line, '
      'nothing painted under the chart, the goal label whole', (tester) async {
    await _pump(tester, [84, 82, 80], target: 75.5);
    final data = _data(tester);
    expect(data.extraLinesData.horizontalLines, hasLength(2));
    final goal = data.extraLinesData.horizontalLines.last;
    expect(goal.y, 75.5);
    expect(goal.label.labelResolver(goal), 'Goal: 76kg');
    expect(goal.label.alignment, Alignment.topLeft);
    expect(data.lineBarsData.first.belowBarData.show, isTrue);
    expect(_underlay, findsNothing);
  });

  testWidgets('Home (goal not kept in range): a goal under the data draws no '
      'line and does not stretch the axis', (tester) async {
    await _pump(tester, [84, 82, 80], target: 75.5, goalInRange: false);
    final data = _data(tester);
    // Only the axis line.
    expect(data.extraLinesData.horizontalLines, hasLength(1));
    expect(data.extraLinesData.horizontalLines.single.y, data.minY);
    final a = weightTrendYAxis(80, 84);
    expect(data.minY, closeTo(a.min, 1e-9));
    expect(data.maxY, closeTo(a.max, 1e-9));
    expect(data.minY > 75.5, isTrue);
  });

  testWidgets('a Cut with progress: axis line, START line (label under it, at '
      'the right), goal line last (label above it); no gold area; the fill and '
      'the "to go" text under the chart', (tester) async {
    await _pump(tester, [84, 82, 80],
        target: 75.5,
        progress: const WeightTrendProgress(lose: true, toGoKg: 4.5));
    final data = _data(tester);
    final lines = data.extraLinesData.horizontalLines;
    expect(lines, hasLength(3));
    expect(lines.first.y, data.minY);
    expect(lines[1].y, 84);
    expect(lines[1].label.labelResolver(lines[1]), 'START 84.0');
    expect(lines[1].label.alignment, Alignment.bottomRight);
    expect(lines.last.y, 75.5);
    expect(lines.last.label.labelResolver(lines.last), 'Goal: 75.5kg');
    expect(lines.last.label.alignment, Alignment.topLeft);
    expect(data.lineBarsData.first.belowBarData.show, isFalse);

    final p = _painter(tester);
    expect(p.toGoText, '4.5 KG TO GO');
    expect(p.lines, isEmpty, reason: 'no lane here');
    // The plot: 320 - 34 wide, 260 - 20 high.
    expect(p.plotSize, const Size(286, 240));
    double y(double kg) =>
        240 - (kg - data.minY) / (data.maxY - data.minY) * 240;
    expect(p.latestY, moreOrLessEquals(y(80)));
    expect(p.goalY, moreOrLessEquals(y(75.5)));
    expect(p.toGoBracket!.from, moreOrLessEquals(y(80) + 7));
    expect(p.toGoBracket!.to, moreOrLessEquals(y(75.5)));
    // The fill: every outline point on or under the start level, and it
    // reaches the latest point.
    expect(p.fill, isNotEmpty);
    for (final o in p.fill) {
      expect(o.dy, greaterThanOrEqualTo(y(84) - 0.001));
    }
    expect(p.fill.any((o) => (o.dy - y(80)).abs() < 0.001 && o.dx > 285),
        isTrue);
    // Under the chart.
    final stack = tester.widget<Stack>(find
        .ancestor(of: find.byType(LineChart), matching: find.byType(Stack))
        .first);
    expect(stack.children.last, isA<LineChart>());
  });

  testWidgets('a Build with progress: the labels swap sides', (tester) async {
    await _pump(tester, [60, 61, 62],
        target: 65,
        progress: const WeightTrendProgress(lose: false, toGoKg: 3));
    final lines = _data(tester).extraLinesData.horizontalLines;
    expect(lines[1].label.alignment, Alignment.topRight);
    expect(lines.last.label.alignment, Alignment.bottomLeft);
    final p = _painter(tester);
    expect(p.toGoBracket!.from, moreOrLessEquals(p.latestY - 7));
    for (final o in p.fill) {
      expect(o.dy, lessThanOrEqualTo(p.fill.first.dy + 0.001));
    }
  });

  testWidgets('progress with nothing to go (reached): the start and the fill, '
      'no text and no bracket', (tester) async {
    await _pump(tester, [84, 80, 76.2],
        target: 76,
        progress: const WeightTrendProgress(lose: true, toGoKg: null));
    final p = _painter(tester);
    expect(p.toGoText, isNull);
    expect(p.toGoBracket, isNull);
    expect(p.fill, isNotEmpty);
    expect(_data(tester).extraLinesData.horizontalLines, hasLength(3));
  });

  testWidgets('the start line is dim, the goal line green', (tester) async {
    await _pump(tester, [84, 82, 80],
        target: 76,
        progress: const WeightTrendProgress(lose: true, toGoKg: 4));
    final lines = _data(tester).extraLinesData.horizontalLines;
    expect(lines[1].color, AppColors.textDim.withValues(alpha: 0.55));
    expect(lines.last.color, AppColors.ok.withValues(alpha: 0.5));
  });
}
