// Weight photo timeline, slice 2b-i (docs/plans/weight-photo-markers.md,
// section 3 + 10.6): which graph points carry a photo ring, and which ring a
// tap opens. Pure rules, hand-computed expectations.
//
// Calendar anchors: 2026-11-30, 2026-12-07 and 2026-12-14 are Mondays;
// 2026-12-06 is a Sunday; 2026-12-02 a Wednesday.
import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

WeightTrendPoint _w(String d, double kg) =>
    WeightTrendPoint(date: d, weight: kg);

/// A photo taken at 06:30 UTC (noon IST) of [date] plus [hours].
WeightTrendPhoto _photo(String id, String date,
    {double? kg, int hours = 0}) {
  final day = weightTrendDay(date)!;
  return WeightTrendPhoto(
    id: id,
    day: day,
    takenAt: day.add(Duration(hours: 6 + hours, minutes: 30)),
    weightKg: kg,
  );
}

const _daily = WeightTrendGranularity.daily;
const _weekly = WeightTrendGranularity.weekly;
const _monthly = WeightTrendGranularity.monthly;

void main() {
  group('daily', () {
    // Drawn points at x = 0 (80), 3 (77), 5 (76).
    final buckets = weightTrendBuckets([
      _w('2026-12-01', 80),
      _w('2026-12-04', 77),
      _w('2026-12-06', 76),
    ], _daily);

    test('a photo on a weigh-in day sits on that point', () {
      final m = weightTrendMarkers(buckets, _daily, [_photo('p', '2026-12-04')])
          .single;
      expect(m.bucketIndex, 1);
      expect(m.x, 3);
      expect(m.y, 77);
      expect(m.photoIds, ['p']);
    });

    test('a photo on a day with no weigh-in: its own ring at the saved weight',
        () {
      final m = weightTrendMarkers(
              buckets, _daily, [_photo('p', '2026-12-02', kg: 78.5)])
          .single;
      expect(m.bucketIndex, isNull);
      expect(m.x, 1);
      expect(m.y, 78.5);
    });

    test('with no saved weight it sits on the straight line between the '
        'points around it', () {
      final m =
          weightTrendMarkers(buckets, _daily, [_photo('p', '2026-12-02')])
              .single;
      // 80 -> 77 over 3 days, one day in.
      expect(m.x, 1);
      expect(m.y, closeTo(79, 1e-9));
    });

    test('after the last point with no saved weight: the last weight', () {
      final m =
          weightTrendMarkers(buckets, _daily, [_photo('p', '2026-12-08')])
              .single;
      expect(m.bucketIndex, isNull);
      expect(m.x, 7);
      expect(m.y, 76);
    });

    test('a photo before the first drawn point gets no ring', () {
      expect(
          weightTrendMarkers(
              buckets, _daily, [_photo('p', '2026-11-29', kg: 81)]),
          isEmpty);
    });

    test('photos of one day share one ring, in capture order, not id order',
        () {
      final m = weightTrendMarkers(buckets, _daily, [
        _photo('a-later', '2026-12-04', hours: 5),
        _photo('z-earlier', '2026-12-04'),
      ]).single;
      expect(m.photoIds, ['z-earlier', 'a-later']);
    });

    test('a daily period is the day: a Sunday photo does not join Monday',
        () {
      final b = weightTrendBuckets(
          [_w('2026-11-30', 80), _w('2026-12-07', 78)], _daily);
      final m = weightTrendMarkers(b, _daily, [_photo('p', '2026-12-06')])
          .single;
      expect(m.bucketIndex, isNull);
      expect(m.x, 6);
    });
  });

  group('weekly', () {
    // Week of 30 Nov: Mon 80, Wed 78 -> one point at Wed (x 0), weight 79.
    // Week of 14 Dec: Tue 15 Dec 75 -> one point at x 13.
    final buckets = weightTrendBuckets([
      _w('2026-11-30', 80),
      _w('2026-12-02', 78),
      _w('2026-12-15', 75),
    ], _weekly);

    test('a photo anywhere in the week joins the week point, at its x', () {
      final markers = weightTrendMarkers(buckets, _weekly, [
        _photo('mon', '2026-11-30'), // before the point's own day (Wed)
        _photo('sun', '2026-12-06'), // the week's last day
      ]);
      final m = markers.single;
      expect(m.bucketIndex, 0);
      expect(m.x, 0);
      expect(m.y, 79);
      expect(m.photoIds, ['mon', 'sun']);
    });

    test('a Sunday photo and the Monday after it are different weeks', () {
      final markers = weightTrendMarkers(buckets, _weekly, [
        _photo('sun', '2026-12-06'),
        _photo('mon', '2026-12-07'),
      ]);
      expect([for (final m in markers) m.bucketIndex], [0, null]);
      expect([for (final m in markers) m.x], [0, 5]);
    });

    test('free photos of one week share one ring at the latest photo day',
        () {
      final m = weightTrendMarkers(buckets, _weekly, [
        _photo('thu', '2026-12-10'),
        _photo('mon', '2026-12-07'),
      ]).single;
      expect(m.bucketIndex, isNull);
      expect(m.x, 8); // Thu 10 Dec, 8 days after Wed 2 Dec
      expect(m.photoIds, ['mon', 'thu']);
      // No saved weight: 79 -> 75 over 13 days, 8 days in.
      expect(m.y, closeTo(79 - 4 * 8 / 13, 1e-9));
    });

    test('the saved weight of the latest photo that HAS one is used', () {
      // Only the older photo has a weight.
      var m = weightTrendMarkers(buckets, _weekly, [
        _photo('mon', '2026-12-07', kg: 77.7),
        _photo('thu', '2026-12-10'),
      ]).single;
      expect(m.y, 77.7);
      // Both have one: the later photo's.
      m = weightTrendMarkers(buckets, _weekly, [
        _photo('mon', '2026-12-07', kg: 77.7),
        _photo('thu', '2026-12-10', kg: 76.9),
      ]).single;
      expect(m.y, 76.9);
    });

    test('a free week before the first point gets no ring', () {
      expect(weightTrendMarkers(buckets, _weekly, [_photo('p', '2026-11-28')]),
          isEmpty);
    });
  });

  group('monthly', () {
    // Jan point at 5 Jan (x 0, 80), Mar point at 10 Mar (x 64, 76).
    final buckets = weightTrendBuckets(
        [_w('2027-01-05', 80), _w('2027-03-10', 76)], _monthly);

    test('31 Jan joins January; 1 Feb is its own ring', () {
      final markers = weightTrendMarkers(buckets, _monthly, [
        _photo('jan', '2027-01-31'),
        _photo('feb', '2027-02-01'),
      ]);
      expect(markers, hasLength(2));
      expect(markers[0].bucketIndex, 0);
      expect(markers[0].x, 0);
      expect(markers[1].bucketIndex, isNull);
      expect(markers[1].x, 27);
      expect(markers[1].y, closeTo(80 - 4 * 27 / 64, 1e-9));
    });
  });

  group('totals', () {
    test('fewer than two drawn points: no rings', () {
      final one = weightTrendBuckets([_w('2026-12-01', 80)], _daily);
      expect(weightTrendMarkers(one, _daily, [_photo('p', '2026-12-01')]),
          isEmpty);
      expect(weightTrendMarkers(const [], _daily, [_photo('p', '2026-12-01')]),
          isEmpty);
    });

    test('no photos: no rings', () {
      final b = weightTrendBuckets(
          [_w('2026-12-01', 80), _w('2026-12-04', 77)], _daily);
      expect(weightTrendMarkers(b, _daily, const []), isEmpty);
    });

    test('x is strictly increasing across point rings and free rings', () {
      final b = weightTrendBuckets([
        _w('2026-11-30', 80),
        _w('2026-12-02', 78),
        _w('2026-12-15', 75),
        _w('2026-12-29', 74),
      ], _weekly);
      final markers = weightTrendMarkers(b, _weekly, [
        _photo('a', '2026-12-01'),
        _photo('b', '2026-12-09'),
        _photo('c', '2026-12-16'),
        _photo('d', '2026-12-23'),
        _photo('e', '2026-12-30'),
        _photo('f', '2027-01-06'),
      ]);
      expect(markers, hasLength(6));
      for (var i = 1; i < markers.length; i++) {
        expect(markers[i].x, greaterThan(markers[i - 1].x), reason: 'at $i');
      }
    });
  });

  group('weightTrendPlotPixel', () {
    const plot = Size(200, 100);
    Offset px(double x, double y) => weightTrendPlotPixel(x, y,
        minX: 0, maxX: 10, minY: 70, maxY: 80, plotSize: plot);

    test('the four corners and the middle', () {
      expect(px(0, 70), const Offset(0, 100)); // bottom-left
      expect(px(0, 80), const Offset(0, 0)); // top-left
      expect(px(10, 70), const Offset(200, 100));
      expect(px(10, 80), const Offset(200, 0));
      expect(px(5, 75), const Offset(100, 50));
    });
  });

  group('weightTrendMarkerHit', () {
    const ring = Offset(100, 50);

    test('on the ring, and just inside / outside 22 px', () {
      expect(weightTrendMarkerHit(ring, const [ring], const []), 0);
      expect(
          weightTrendMarkerHit(const Offset(121, 50), const [ring], const []),
          0);
      expect(
          weightTrendMarkerHit(const Offset(123, 50), const [ring], const []),
          isNull);
      expect(kWeightTrendMarkerHitRadiusPx, 22);
    });

    test('far above the ring at the same x is not a hit', () {
      expect(
          weightTrendMarkerHit(const Offset(100, 10), const [ring], const []),
          isNull);
    });

    test('the nearest of two rings', () {
      const other = Offset(118, 50);
      expect(
          weightTrendMarkerHit(
              const Offset(112, 50), const [ring, other], const []),
          1);
      expect(
          weightTrendMarkerHit(
              const Offset(106, 50), const [ring, other], const []),
          0);
    });

    test('a plain point nearer to the tap than the ring keeps its tooltip',
        () {
      const plain = Offset(120, 50);
      // 12 px from the ring, 8 px from the plain point.
      expect(
          weightTrendMarkerHit(const Offset(112, 50), const [ring], const [plain]),
          isNull);
      // 8 px from the ring, 12 px from the plain point.
      expect(
          weightTrendMarkerHit(const Offset(108, 50), const [ring], const [plain]),
          0);
    });

    test('no rings: null', () {
      expect(weightTrendMarkerHit(ring, const [], const [ring]), isNull);
    });
  });
}
