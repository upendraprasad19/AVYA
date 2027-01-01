// OI-645 (founder web observations 3, 6, 8, 9 of 2026-12-07): the ONE weight
// graph. Through the real Home card: every range draws every weigh-in, the
// left labels cannot overlap, the bottom labels follow the width rule.
// Through the graph itself: the viewer's cursor mode. And a pin that the
// shared widgets hold exactly one line chart.
library;

import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// [n] consecutive days ending 2026-12-07; day i (0 = oldest) weighs [kgOf].
List<WeightTrendPoint> _run(int n, double Function(int i) kgOf) {
  final end = DateTime.utc(2026, 12, 7);
  return [
    for (var i = 0; i < n; i++)
      WeightTrendPoint(
          date: _d(end.subtract(Duration(days: n - 1 - i))), weight: kgOf(i)),
  ];
}

Future<void> _pumpCard(WidgetTester tester, List<WeightTrendPoint> entries,
    {double target = 0, double width = 360}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: WeightTrendChart(entries: entries, targetWeight: target),
        ),
      ),
    ),
  ));
  // A second frame: the bottom labels measure themselves after the first.
  await tester.pump();
  await tester.pump();
}

Future<void> _chip(WidgetTester tester, String label) async {
  // The chip row scrolls sideways on a narrow screen.
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump();
}

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

/// The texts of the chart's left axis (left of the plot) and their rects.
List<({String text, Rect rect})> _leftLabels(WidgetTester tester) {
  final chart = tester.getRect(find.byType(LineChart));
  final out = <({String text, Rect rect})>[];
  for (final e in find
      .descendant(of: find.byType(LineChart), matching: find.byType(Text))
      .evaluate()) {
    final rect = tester.getRect(find.byWidget(e.widget));
    if (rect.center.dx < chart.left + kWeightTrendLeftReserved) {
      out.add((text: (e.widget as Text).data ?? '', rect: rect));
    }
  }
  return out;
}

void main() {
  group('every range draws every weigh-in (W2)', () {
    // 400 daily weigh-ins.
    final entries = _run(400, (i) => 90 - i / 100);
    const drawn = {'1W': 9, '1M': 32, '3M': 92, '6M': 182, '1Y': 367, 'All': 400};

    for (final e in drawn.entries) {
      testWidgets('${e.key}: ${e.value} points, no caption', (tester) async {
        await _pumpCard(tester, entries);
        await _chip(tester, e.key);
        expect(_data(tester).lineBarsData[0].spots, hasLength(e.value));
        expect(find.byKey(const Key('weight_trend_caption')), findsNothing);
        expect(find.textContaining('AVERAGE'), findsNothing);
      });
    }

    testWidgets('the default chip (3M) is not averaged either', (tester) async {
      await _pumpCard(tester, entries);
      final spots = _data(tester).lineBarsData[0].spots;
      expect(spots, hasLength(92));
      // Consecutive days.
      expect(spots[1].x - spots[0].x, 1);
      expect(spots.last.y, closeTo(90 - 3.99, 1e-9));
    });
  });

  group('left axis labels (observation 3)', () {
    // The two series the founder saw labels overlap on.
    final wide = _run(30, (i) => 80.6 - (80.6 - 68.4) * i / 29);
    final narrow = _run(30, (i) => 79.6 + (81.2 - 79.6) * (i % 7) / 6);

    Future<void> check(WidgetTester tester, List<WeightTrendPoint> entries,
        {double target = 0}) async {
      await _pumpCard(tester, entries, target: target);
      await _chip(tester, '1M');
      final labels = _leftLabels(tester);
      expect(labels.length >= 3, isTrue, reason: 'labels: $labels');
      final texts = [for (final l in labels) l.text];
      expect(texts.toSet().length, texts.length,
          reason: 'a number printed twice: $texts');
      final sorted = [...labels]
        ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      for (var i = 1; i < sorted.length; i++) {
        expect(sorted[i].rect.top >= sorted[i - 1].rect.bottom, isTrue,
            reason: '${sorted[i - 1].text} overlaps ${sorted[i].text}');
      }
      // Every label is a multiple of the step.
      final data = _data(tester);
      final step = data.titlesData.leftTitles.sideTitles.interval!;
      for (final t in texts) {
        final q = double.parse(t) / step;
        expect((q - q.roundToDouble()).abs() < 1e-9, isTrue, reason: t);
      }
    }

    testWidgets('68.4 to 80.6 with a 70 kg goal', (tester) async {
      await check(tester, wide, target: 70);
    });

    testWidgets('79.6 to 81.2', (tester) async {
      await check(tester, narrow);
    });

    testWidgets('the axis is the pure rule\'s', (tester) async {
      await _pumpCard(tester, wide, target: 70);
      await _chip(tester, '1M');
      final data = _data(tester);
      final a = weightTrendYAxis(68.4, 80.6);
      expect(data.minY, a.min);
      expect(data.maxY, a.max);
      expect(data.titlesData.leftTitles.sideTitles.interval, a.step);
      expect(data.gridData.horizontalInterval, a.step);
    });
  });

  group('bottom axis', () {
    testWidgets('the interval is the width rule\'s, for both label formats '
        'and two widths', (tester) async {
      final entries = _run(400, (i) => 80);
      for (final width in [360.0, 520.0]) {
        await _pumpCard(tester, entries, width: width);
        for (final chip in ['3M', 'All']) {
          await _chip(tester, chip);
          final data = _data(tester);
          final plotWidth = tester.getSize(find.byType(LineChart)).width -
              kWeightTrendLeftReserved;
          final span = data.maxX.round();
          final titles = data.titlesData.bottomTitles.sideTitles;
          expect(
              titles.interval,
              weightTrendXInterval(
                  data.maxX,
                  weightTrendXIntervals(
                      plotWidth, weightTrendXLabelChars(span))),
              reason: '$chip at $width');
          expect(titles.minIncluded, isTrue);
          expect(titles.maxIncluded, isFalse);
        }
      }
    });

    testWidgets('the date labels: day and month on 3M, month and year on All',
        (tester) async {
      await _pumpCard(tester, _run(400, (i) => 80));
      expect(find.text('7 Dec'), findsOneWidget);
      await _chip(tester, 'All');
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(find.text('7 Dec'), findsNothing);
    });

    testWidgets('the axis lines and the goal line are drawn under the bars',
        (tester) async {
      // Flat 80 draws 79..81: a goal of 80.5 is on the axis.
      await _pumpCard(tester, _run(10, (i) => 80), target: 80.5);
      final extra = _data(tester).extraLinesData;
      expect(extra.extraLinesOnTop, isFalse);
      expect(extra.horizontalLines.first.y, _data(tester).minY);
      expect(extra.horizontalLines.first.color, AppColors.border);
      expect(extra.horizontalLines.last.y, 80.5);
      // In the upper half its label sits under the line, inside the plot.
      expect(extra.horizontalLines.last.label.alignment, Alignment.bottomLeft);
      expect(extra.verticalLines.single.x, 0);
      expect(_data(tester).borderData.show, isFalse);
    });

    testWidgets('a goal off the axis (Home) draws no goal line; the card '
        'says where it is', (tester) async {
      await _pumpCard(tester, _run(10, (i) => 80), target: 78);
      final extra = _data(tester).extraLinesData;
      expect(extra.horizontalLines, hasLength(1));
      expect(_data(tester).minY, closeTo(79, 1e-9));
      expect(find.text('GOAL 78 KG ↓'), findsOneWidget);
    });
  });

  group('cursor mode (the photo viewer)', () {
    final days = [
      WeightTrendDayPoint(day: DateTime.utc(2026, 12, 1), weight: 80),
      WeightTrendDayPoint(day: DateTime.utc(2026, 12, 3), weight: 79),
      WeightTrendDayPoint(day: DateTime.utc(2026, 12, 10), weight: 78),
    ];

    Future<({List<double> moves, List<int> releases})> pump(
        WidgetTester tester,
        {double? x, double? y}) async {
      final moves = <double>[];
      final releases = <int>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 120,
            child: WeightTrendGraph(
              chartKey: const Key('g'),
              days: days,
              markers: const <WeightTrendMarker>[],
              maxYIntervals: 3,
              cursor: WeightTrendCursor(
                  x: x,
                  y: y,
                  onMove: moves.add,
                  onRelease: () => releases.add(1)),
            ),
          ),
        ),
      ));
      await tester.pump();
      return (moves: moves, releases: releases);
    }

    testWidgets('no built-in touches; the key is on the chart; three '
        'intervals at most', (tester) async {
      await pump(tester);
      final chart = tester.widget<LineChart>(find.byKey(const Key('g')));
      expect(chart.data.lineTouchData.handleBuiltInTouches, isFalse);
      expect(chart.duration, Duration.zero);
      final a = weightTrendYAxis(78, 80, maxIntervals: 3);
      expect(chart.data.minY, a.min);
      expect(chart.data.maxY, a.max);
    });

    testWidgets('without a cursor: one bar, only the axis line', (tester) async {
      await pump(tester);
      final data = _data(tester);
      expect(data.lineBarsData, hasLength(1));
      expect(data.extraLinesData.verticalLines, hasLength(1));
    });

    testWidgets('with a cursor: a hairline at its x (the LAST vertical line) '
        'and a one-spot bar with a filled gold dot', (tester) async {
      await pump(tester, x: 2, y: 79);
      final data = _data(tester);
      expect(data.extraLinesData.verticalLines, hasLength(2));
      expect(data.extraLinesData.verticalLines.last.x, 2);
      expect(data.extraLinesData.verticalLines.last.color, AppColors.textMute);
      expect(data.lineBarsData, hasLength(2));
      final bar = data.lineBarsData.last;
      expect(bar.spots, [const FlSpot(2, 79)]);
      expect(bar.barWidth, 0);
      final dot = bar.dotData.getDotPainter(bar.spots[0], 0, bar, 0)
          as FlDotCirclePainter;
      expect(dot.radius, 5);
      expect(dot.color, AppColors.accent);
    });

    testWidgets('a real drag reports moves and then one release; a hover '
        'reports neither', (tester) async {
      final seen = await pump(tester);
      final r = tester.getRect(find.byType(LineChart));
      final gesture = await tester.startGesture(
          Offset(r.left + kWeightTrendLeftReserved + 20, r.center.dy));
      await tester.pump();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(seen.moves, isNotEmpty);
      expect(seen.releases, isEmpty);
      // Data x grows to the right.
      expect(seen.moves.last > seen.moves.first, isTrue);
      await gesture.up();
      await tester.pump();
      expect(seen.releases, hasLength(1));

      final before = seen.moves.length;
      final cb = _data(tester).lineTouchData.touchCallback!;
      cb(FlPointerHoverEvent(const PointerHoverEvent()), null);
      expect(seen.moves, hasLength(before));
      expect(seen.releases, hasLength(1));
    });
  });

  test('one graph: the shared widgets hold exactly one line chart, and the '
      'viewer\'s view builds none of its own (presence only)', () {
    final withChart = <String>[];
    for (final f in Directory('lib/shared/widgets').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (RegExp(r'\bLineChart\(').hasMatch(f.readAsStringSync())) {
        withChart.add(f.path.replaceAll(r'\', '/'));
      }
    }
    expect(withChart, ['lib/shared/widgets/weight_trend_graph.dart']);
    final view = File(
            'lib/features/profile/widgets/photo_timeline_graph_view.dart')
        .readAsStringSync();
    expect(RegExp(r'\bLineChart\(').hasMatch(view), isFalse);
    expect(view.contains('WeightTrendGraph('), isTrue);
  });

  test('one graph, Reports too (OI-645 part A2): no weight file of Home or '
      'Profile builds a line chart of its own, and the Reports screen builds '
      'none at all (presence only)', () {
    final own = <String>[];
    for (final dir in ['lib/features/home', 'lib/features/profile']) {
      for (final f in Directory(dir).listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final path = f.path.replaceAll(r'\', '/');
        if (!path.contains('weight')) continue;
        if (RegExp(r'\bLineChart\(').hasMatch(f.readAsStringSync())) {
          own.add(path);
        }
      }
    }
    expect(own, isEmpty);
    final reports = File('lib/features/profile/screens/reports_screen.dart')
        .readAsStringSync();
    expect(RegExp(r'\bLineChart\(').hasMatch(reports), isFalse);
    expect(reports.contains('fl_chart'), isFalse);
    expect(reports.contains('ReportWeightTrendCard('), isTrue);
  });
}
