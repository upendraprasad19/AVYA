// Weight photo timeline, slice 2b-i (docs/plans/weight-photo-markers.md,
// section 4): the real WEIGHT TREND chart draws gold photo rings as a second
// bar, leaves a chart with no rings exactly as it was, and a tap ON a ring
// (and only there) reports that ring.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

WeightTrendPhoto _photo(String id, DateTime day, {double? kg}) =>
    WeightTrendPhoto(
        id: id,
        day: day,
        takenAt: day.add(const Duration(hours: 6, minutes: 30)),
        weightKg: kg);

final _start = DateTime.utc(2026, 11, 23); // a Monday

/// Weigh-ins on [days] (offsets from [_start]), all [kg] unless [kgOf] says.
List<WeightTrendPoint> _entries(Iterable<int> days,
        {double kg = 80, double Function(int day)? kgOf}) =>
    [
      for (final i in days)
        WeightTrendPoint(
            date: _d(_start.add(Duration(days: i))),
            weight: kgOf == null ? kg : kgOf(i)),
    ];

Future<List<WeightTrendMarker>> _pump(
  WidgetTester tester,
  List<WeightTrendPoint> entries, {
  List<WeightTrendPhoto> photos = const [],
  double target = 0,
  bool withCallback = true,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final taps = <WeightTrendMarker>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: WeightTrendChart(
            entries: entries,
            targetWeight: target,
            photos: photos,
            onPhotoMarkerTap: withCallback ? taps.add : null,
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return taps;
}

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

void main() {
  // 14 days with no weigh-in on day 5: under 4 weekly points, so the default
  // 3M chip draws every weigh-in day (13 points, x = 0..13 without 5).
  final gapAtFive = _entries([0, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13]);

  testWidgets('no photos: one bar and no tap callback (the chart as it was)',
      (tester) async {
    await _pump(tester, gapAtFive);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(1));
    expect(data.lineBarsData.single.spots, hasLength(13));
    expect(data.minX, 0);
    expect(data.maxX, 13);
    expect(data.minY, 79);
    expect(data.maxY, 81);
    expect(data.lineTouchData.touchCallback, isNull);
  });

  testWidgets('photos that yield no ring: still one bar and no callback',
      (tester) async {
    await _pump(tester, gapAtFive,
        photos: [_photo('old', _start.subtract(const Duration(days: 3)))]);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(1));
    expect(data.lineTouchData.touchCallback, isNull);
  });

  testWidgets('photos: a second bar holds the rings; bar 0 is untouched; the '
      'drawn (daily) granularity decides the period', (tester) async {
    await _pump(tester, gapAtFive, photos: [
      _photo('on-point', _start.add(const Duration(days: 2))),
      // Day 5 has no weigh-in. The chip ASKS for weekly points but draws
      // daily ones, so this is its own ring at x = 5, not the week's point.
      _photo('free', _start.add(const Duration(days: 5)), kg: 80.4),
    ]);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(2));
    expect(data.lineBarsData[0].spots, hasLength(13));
    final rings = data.lineBarsData[1];
    expect(rings.spots, [const FlSpot(2, 80), const FlSpot(5, 80.4)]);
    expect(rings.barWidth, 0);
    expect(rings.dotData.show, isTrue);
    expect(data.lineTouchData.touchCallback, isNotNull);
  });

  testWidgets('rings draw with no callback given, and then no touch callback '
      'is installed', (tester) async {
    await _pump(tester, gapAtFive,
        photos: [_photo('p', _start.add(const Duration(days: 2)))],
        withCallback: false);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(2));
    expect(data.lineTouchData.touchCallback, isNull);
  });

  testWidgets('rings show their dots when the line hides its own (30+ points)',
      (tester) async {
    await _pump(tester, _entries(List.generate(20, (i) => i)),
        photos: [_photo('p', _start.add(const Duration(days: 3)))]);
    await tester.tap(find.text('1M'));
    await tester.pumpAndSettle();
    // 20 points: dots on. Now a longer series on 1M.
    await _pump(tester, _entries(List.generate(31, (i) => i)),
        photos: [_photo('p', _start.add(const Duration(days: 3)))]);
    await tester.tap(find.text('1M'));
    await tester.pumpAndSettle();
    final data = _data(tester);
    expect(data.lineBarsData[0].spots.length, greaterThan(30));
    expect(data.lineBarsData[0].dotData.show, isFalse);
    expect(data.lineBarsData[1].dotData.show, isTrue);
  });

  testWidgets('the axes widen for a ring after the last point and for a saved '
      'weight off the line, with and without a goal', (tester) async {
    final photos = [
      _photo('after', _start.add(const Duration(days: 16)), kg: 84),
    ];
    await _pump(tester, gapAtFive, photos: photos);
    var data = _data(tester);
    expect(data.maxX, 16);
    expect(data.maxY, 85); // the saved weight + 1
    expect(data.minY, 79);

    await _pump(tester, gapAtFive, photos: photos, target: 75);
    data = _data(tester);
    expect(data.maxY, 85);
    expect(data.minY, 74); // the goal - 1, as before
  });

  testWidgets('the tooltip ignores a ring and keeps the point text, whichever '
      'bar comes first; a ring draws no touch indicator', (tester) async {
    await _pump(tester, gapAtFive,
        photos: [_photo('p', _start.add(const Duration(days: 2)))]);
    final data = _data(tester);
    final line = data.lineBarsData[0];
    final rings = data.lineBarsData[1];
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(rings, 1, rings.spots[0]),
      LineBarSpot(line, 0, line.spots[2]),
    ]);
    expect(items, hasLength(2));
    expect(items[0], isNull);
    expect(items[1]!.text, '80.0 kg\n25 Nov');

    final indicator = data.lineTouchData.getTouchedSpotIndicator;
    expect(indicator(rings, [0]), [null]);
    expect(indicator(line, [2]).single, isNotNull);
  });

  group('tap', () {
    // Two weigh-ins 10 days apart, both 80: minY 79, maxY 81. The photo is on
    // the last weigh-in day, so its ring is at x = maxX and y = the middle of
    // the axis: the RIGHT edge of the plot, at half the plot's height. That
    // position needs none of the hit rule's own arithmetic.
    final entries = _entries([0, 10]);
    final photos = [
      _photo('older', _start.add(const Duration(days: 10))),
      WeightTrendPhoto(
          id: 'latest',
          day: _start.add(const Duration(days: 10)),
          takenAt: _start.add(const Duration(days: 10, hours: 12))),
    ];

    Offset ringCentre(WidgetTester tester) {
      final r = tester.getRect(find.byType(LineChart));
      return Offset(r.right, r.top + (r.height - 20) / 2);
    }

    testWidgets('a real tap on the ring reports it', (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      await tester.tapAt(ringCentre(tester) + const Offset(-1, 0));
      await tester.pump();
      expect(taps, hasLength(1));
      expect(taps.single.photoIds, ['older', 'latest']);
      expect(taps.single.bucketIndex, 1);
    });

    testWidgets('15 px above the ring still opens it; 30 px above does not',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      await tester.tapAt(ringCentre(tester) + const Offset(-1, -15));
      await tester.pump();
      expect(taps, hasLength(1));
      await tester.tapAt(ringCentre(tester) + const Offset(-1, -30));
      await tester.pump();
      expect(taps, hasLength(1), reason: '30 px away is outside the ring');
    });

    testWidgets('a real tap on the plain point at the other end does nothing',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      final r = tester.getRect(find.byType(LineChart));
      // The first weigh-in: x = 0 is the plot's left edge (34 px in).
      await tester.tapAt(Offset(r.left + 34 + 1, r.top + (r.height - 20) / 2));
      await tester.pump();
      expect(taps, isEmpty);
    });

    testWidgets('only a tap-up counts: a tap-down on the ring reports nothing',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      final data = _data(tester);
      final plotW = tester.getSize(find.byType(LineChart)).width - 34;
      final onRing = Offset(plotW, 65); // plot coordinates
      data.lineTouchData.touchCallback!(
          FlTapDownEvent(TapDownDetails(localPosition: onRing)), null);
      expect(taps, isEmpty);
      data.lineTouchData.touchCallback!(
          FlTapUpEvent(TapUpDetails(
              localPosition: onRing, kind: PointerDeviceKind.touch)),
          null);
      expect(taps, hasLength(1));
    });
  });
}
