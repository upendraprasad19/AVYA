// OI-645 part A2 (plan docs/plans/web-obs-reports-weight-graph.md, sections
// 3.1 and 8): the range's two parts, and the shared card's footer slot. The
// footer gets the weigh-in days INSIDE the chosen range (founder decision W9),
// never the older point the graph joins in.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';
import '../helpers/large_text.dart';

WeightTrendPoint _p(String date, double kg) =>
    WeightTrendPoint(date: date, weight: kg);

void main() {
  group('weightTrendWindowParts', () {
    // The latest weigh-in is 2026-12-08; a 7-day window's cutoff day is 1 Dec.
    final series = [
      _p('2026-04-01', 82),
      _p('2026-11-30', 81), // one day BEFORE the cutoff day: carried in
      _p('2026-12-01', 80.5), // ON the cutoff day: inside
      _p('2026-12-05', 80),
      _p('2026-12-08', 79.5),
    ];

    test('a window: the points from the cutoff day on are inside; the LAST '
        'earlier point is carried, alone', () {
      final parts = weightTrendWindowParts(series, const Duration(days: 7));
      expect(parts.carried?.date, '2026-11-30');
      expect([for (final p in parts.inWindow) p.date],
          ['2026-12-01', '2026-12-05', '2026-12-08']);
    });

    test('All: everything inside, nothing carried', () {
      final parts = weightTrendWindowParts(series, null);
      expect(parts.carried, isNull);
      expect(parts.inWindow, hasLength(5));
    });

    test('nothing before the window: nothing carried', () {
      final parts =
          weightTrendWindowParts(series.sublist(2), const Duration(days: 7));
      expect(parts.carried, isNull);
      expect(parts.inWindow, hasLength(3));
    });

    test('one point, and no point', () {
      final one = weightTrendWindowParts(
          [_p('2026-12-08', 80)], const Duration(days: 7));
      expect(one.carried, isNull);
      expect(one.inWindow.single.date, '2026-12-08');
      final none = weightTrendWindowParts(const [], const Duration(days: 7));
      expect(none.carried, isNull);
      expect(none.inWindow, isEmpty);
    });

    test('weightTrendWindow is the carried point followed by the inside ones',
        () {
      for (final window in [
        null,
        const Duration(days: 7),
        const Duration(days: 30),
        const Duration(days: 365),
      ]) {
        final parts = weightTrendWindowParts(series, window);
        expect(
          [for (final p in weightTrendWindow(series, window)) p.date],
          [
            if (parts.carried != null) parts.carried!.date,
            for (final p in parts.inWindow) p.date,
          ],
          reason: '$window',
        );
      }
    });
  });

  group('WeightTrendChart.footerBuilder', () {
    final calls = <List<WeightTrendDayPoint>>[];

    Future<void> pump(WidgetTester tester, List<WeightTrendPoint> entries,
        {bool footer = true, double target = 0, String goal = ''}) async {
      calls.clear();
      // Wide: the one-line messages are wider in the test font.
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeightTrendChart(
              entries: entries,
              targetWeight: target,
              goal: goal,
              footerBuilder: !footer
                  ? null
                  : (inRange) {
                      calls.add(inRange);
                      return Text('FOOTER ${inRange.length}',
                          key: const Key('host_footer'));
                    },
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    Future<void> chip(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump();
    }

    final series = [
      _p('2026-04-01', 82),
      _p('2026-11-30', 81),
      _p('2026-12-01', 80.5),
      _p('2026-12-05', 80),
      _p('2026-12-05', 79.9), // a same-day pair: one day, the later row
      _p('2026-12-08', 79.5),
    ];

    testWidgets('3M (the default): the footer gets the days inside the range, '
        'one per day; the graph also draws the carried-in April point',
        (tester) async {
      await pump(tester, series);
      expect(find.byKey(const Key('host_footer')), findsOneWidget);
      expect([for (final d in calls.last) d.day], [
        DateTime.utc(2026, 11, 30),
        DateTime.utc(2026, 12, 1),
        DateTime.utc(2026, 12, 5),
        DateTime.utc(2026, 12, 8),
      ]);
      expect(calls.last[2].weight, 79.9);
      final graph =
          tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph));
      expect(graph.days.first.day, DateTime.utc(2026, 4, 1));
      expect(graph.days, hasLength(5));
    });

    testWidgets('1W: the point one day before the cutoff is drawn but NOT '
        'handed to the footer; the point on the cutoff day is', (tester) async {
      await pump(tester, series);
      await chip(tester, '1W');
      expect([for (final d in calls.last) d.day], [
        DateTime.utc(2026, 12, 1),
        DateTime.utc(2026, 12, 5),
        DateTime.utc(2026, 12, 8),
      ]);
      expect(find.text('FOOTER 3'), findsOneWidget);
      final graph =
          tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph));
      expect(graph.days.first.day, DateTime.utc(2026, 11, 30));
    });

    testWidgets('All: the footer gets every day', (tester) async {
      await pump(tester, series);
      await chip(tester, 'All');
      expect(calls.last, hasLength(5));
      expect(calls.last.first.day, DateTime.utc(2026, 4, 1));
    });

    testWidgets('one weigh-in in range beside a carried-in one: the footer is '
        'called with ONE day (the graph draws two points)', (tester) async {
      await pump(tester, [_p('2026-04-01', 82), _p('2026-12-08', 81)]);
      await chip(tester, '1W');
      expect(calls.last.single.day, DateTime.utc(2026, 12, 8));
      expect(tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph)).days,
          hasLength(2));
    });

    testWidgets('a reached target: with a footer the built-in row is not '
        'drawn; without one it is', (tester) async {
      final reached = [_p('2026-12-01', 76), _p('2026-12-08', 74)];
      await pump(tester, reached, target: 75, goal: 'lose_fat');
      expect(find.byKey(const Key('host_footer')), findsOneWidget);
      expect(find.text("You've reached your goal weight!"), findsNothing);

      await pump(tester, reached, footer: false, target: 75, goal: 'lose_fat');
      expect(find.byKey(const Key('host_footer')), findsNothing);
      expect(find.text("You've reached your goal weight!"), findsOneWidget);
    });

    testWidgets('no weigh-in at all: the empty card, the footer is not asked',
        (tester) async {
      await pump(tester, const []);
      expect(calls, isEmpty);
      expect(find.byKey(const Key('host_footer')), findsNothing);
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the empty weight chart line stays inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: WeightTrendChart(entries: [], targetWeight: 70),
          ),
        ),
      ));
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    final line = find.text('Log your weight to see trends here');
    expect(line, findsOneWidget);
    expect(tester.getBottomRight(line).dx, lessThanOrEqualTo(320));
    expect(tester.widget<Text>(line).textAlign, TextAlign.center,
        reason: 'its second line stands under the first, centred as the line is');
  });
}
