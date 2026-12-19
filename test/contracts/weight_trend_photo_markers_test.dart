// Which drawn days of the weight graph are photo days (green dots), and which
// dot a quick tap opens. Pure. The day rule and the tap rule are OI-645
// (docs/plans/web-obs-shared-weight-graph.md): one point per weigh-in day, and
// a tap goes to the nearest photo dot within 14 px (plain points no longer
// compete: on a dense daily graph a neighbour was almost always nearer).
import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

DateTime _d(int m, int d) => DateTime.utc(2026, m, d);

WeightTrendDayPoint _day(DateTime day, double kg) =>
    WeightTrendDayPoint(day: day, weight: kg);

WeightTrendPhoto _photo(String id, DateTime day, {int hour = 6, double? kg}) =>
    WeightTrendPhoto(
        id: id, day: day, takenAt: day.add(Duration(hours: hour)), weightKg: kg);

void main() {
  final days = [
    _day(_d(12, 1), 80),
    _day(_d(12, 3), 79),
    _day(_d(12, 10), 77.6),
  ]; // x 0, 2, 9

  group('weightTrendMarkers', () {
    test('a photo on a weigh-in day is that day\'s own point', () {
      final m = weightTrendMarkers(days, [_photo('a', _d(12, 3))]).single;
      expect(m.dayIndex, 1);
      expect(m.x, 2);
      expect(m.y, 79);
      expect(m.photoIds, ['a']);
    });

    test('photos of one day are one marker, oldest first (time, then id)', () {
      final m = weightTrendMarkers(days, [
        _photo('late', _d(12, 3), hour: 20),
        _photo('b', _d(12, 3)),
        _photo('a', _d(12, 3)),
      ]).single;
      expect(m.photoIds, ['a', 'b', 'late']);
    });

    test('a photo the day AFTER a weigh-in is not that weigh-in\'s (no week or '
        'month period)', () {
      final ms = weightTrendMarkers(days, [_photo('a', _d(12, 4))]);
      expect(ms.single.dayIndex, isNull);
      expect(ms.single.x, 3);
    });

    test('a photo-only day: at the saved weight of its latest photo that has '
        'one', () {
      final m = weightTrendMarkers(days, [
        _photo('a', _d(12, 6), kg: 78.9),
        _photo('b', _d(12, 6), hour: 9, kg: 78.7),
        _photo('c', _d(12, 6), hour: 12),
      ]).single;
      expect(m.dayIndex, isNull);
      expect(m.x, 5);
      expect(m.y, 78.7);
      expect(m.photoIds, ['a', 'b', 'c']);
    });

    test('a photo-only day with no saved weight sits on the line', () {
      // Between x 2 (79) and x 9 (77.6): x 5 is 3/7 of the way.
      final m = weightTrendMarkers(days, [_photo('a', _d(12, 6))]).single;
      expect(m.y, closeTo(79 - 1.4 * 3 / 7, 1e-9));
    });

    test('after the last point: the last weight; before the first: dropped',
        () {
      final ms = weightTrendMarkers(days, [
        _photo('before', _d(11, 20), kg: 82),
        _photo('after', _d(12, 14)),
      ]);
      expect(ms.single.photoIds, ['after']);
      expect(ms.single.x, 13);
      expect(ms.single.y, 77.6);
    });

    test('sorted by x, strictly increasing', () {
      final ms = weightTrendMarkers(days, [
        _photo('z', _d(12, 14)),
        _photo('y', _d(12, 10)),
        _photo('x', _d(12, 6)),
        _photo('w', _d(12, 1)),
      ]);
      expect([for (final m in ms) m.x], [0, 5, 9, 13]);
      expect([for (final m in ms) m.dayIndex], [0, null, 2, null]);
    });

    test('fewer than two days, or no photos: no markers', () {
      expect(weightTrendMarkers([days.first], [_photo('a', _d(12, 1))]),
          isEmpty);
      expect(weightTrendMarkers(days, const []), isEmpty);
    });
  });

  group('weightTrendPlotPixel', () {
    const size = Size(200, 100);
    test('the corners and the middle', () {
      Offset px(double x, double y) => weightTrendPlotPixel(x, y,
          minX: 0, maxX: 10, minY: 70, maxY: 80, plotSize: size);
      expect(px(0, 70), const Offset(0, 100));
      expect(px(10, 80), const Offset(200, 0));
      expect(px(5, 75), const Offset(100, 50));
    });

    test('a zero range does not divide by zero', () {
      expect(
          weightTrendPlotPixel(3, 70,
              minX: 3, maxX: 3, minY: 70, maxY: 70, plotSize: size),
          Offset.zero);
    });
  });

  group('weightTrendMarkerHit', () {
    test('the radius is 14 px, inclusive', () {
      expect(kWeightTrendMarkerHitRadiusPx, 14);
      const dot = [Offset(100, 50)];
      expect(weightTrendMarkerHit(const Offset(100, 64), dot), 0);
      expect(weightTrendMarkerHit(const Offset(100, 64.5), dot), isNull);
      expect(weightTrendMarkerHit(const Offset(100, 50), const []), isNull);
    });

    test('the nearer of two dots; a tie goes to the later', () {
      const dots = [Offset(100, 50), Offset(110, 50)];
      expect(weightTrendMarkerHit(const Offset(103, 50), dots), 0);
      expect(weightTrendMarkerHit(const Offset(107, 50), dots), 1);
      expect(weightTrendMarkerHit(const Offset(105, 50), dots), 1);
    });

    // The case the old rule failed (it gave the tap to any plain point that
    // was strictly nearer than the dot): a daily series on a 250 px plot.
    for (final span in [90, 365]) {
      test('a $span-day daily series: a tap 4 px from a photo dot opens it, '
          '15 px away opens nothing', () {
        final start = DateTime.utc(2025, 12, 1);
        final series = [
          for (var i = 0; i <= span; i++)
            _day(start.add(Duration(days: i)), 80),
        ];
        final photoDay = start.add(Duration(days: span ~/ 2));
        final markers =
            weightTrendMarkers(series, [_photo('p', photoDay)]);
        const size = Size(250, 130);
        final px = [
          for (final m in markers)
            weightTrendPlotPixel(m.x, m.y,
                minX: 0,
                maxX: span.toDouble(),
                minY: 79,
                maxY: 81,
                plotSize: size),
        ];
        // Neighbouring days are under 3 px apart here, so some plain point
        // is nearer to this tap than the dot is.
        expect(250 / span < 3, isTrue);
        expect(weightTrendMarkerHit(px.single + const Offset(4, 0), px), 0);
        expect(weightTrendMarkerHit(px.single + const Offset(0, -4), px), 0);
        expect(
            weightTrendMarkerHit(px.single + const Offset(15, 0), px), isNull);
      });
    }
  });
}
