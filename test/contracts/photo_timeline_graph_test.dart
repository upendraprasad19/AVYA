// Weight photo timeline, slice 2b-ii PR A (docs/plans/weight-photo-viewer-graph.md,
// section 3.1): the points of the viewer's graph and the cursor rules. Pure.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_graph.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

WeightEntryData _w(String date, double kg) =>
    WeightEntryData(date: date, weight: kg);

PhotoTimelineEntry _p(String id, DateTime day, {int hour = 6, double? kg}) =>
    PhotoTimelineEntry(
      id: id,
      storagePath: 'u/$id.jpg',
      day: day,
      takenAt: day.add(Duration(hours: hour)),
      weightKg: kg,
    );

DateTime _d(int m, int d) => DateTime.utc(2026, m, d);

void main() {
  group('photoTimelineGraph', () {
    test('daily: buckets, a ring on a bucket, free rings between and after, '
        'a photo before the first point has no point', () {
      final g = photoTimelineGraph([
        _w('2026-12-01', 80),
        _w('2026-12-03', 79.5),
        _w('2026-12-10', 79),
      ], [
        _p('before', _d(11, 25)),
        _p('on', _d(12, 3)),
        _p('between', _d(12, 6), kg: 79.3),
        _p('after_a', _d(12, 12)),
        _p('after_b', _d(12, 12), hour: 9),
      ]);
      expect(g.granularity, WeightTrendGranularity.daily);
      expect([for (final p in g.points) p.x], [0, 2, 5, 9, 11]);
      expect([for (final p in g.points) p.y], [80, 79.5, 79.3, 79, 79]);
      expect([for (final p in g.points) p.day],
          [_d(12, 1), _d(12, 3), _d(12, 6), _d(12, 10), _d(12, 12)]);
      expect([for (final p in g.points) p.photoIds], [
        <String>[],
        ['on'],
        ['between'],
        <String>[],
        ['after_a', 'after_b'],
      ]);
      for (final p in g.points) {
        expect(p.periodStart, p.day);
        expect(p.periodEnd, p.day);
      }
      expect(photoTimelinePointOfPhoto('before', g.points), -1);
      expect(photoTimelinePointOfPhoto('on', g.points), 1);
      expect(photoTimelinePointOfPhoto('after_a', g.points), 4);
      expect(photoTimelinePointOfPhoto('nobody', g.points), -1);
    });

    final weekly = [
      _w('2026-10-05', 90), // Monday
      _w('2026-10-07', 89),
      _w('2026-10-14', 88.5),
      _w('2026-10-20', 88),
      _w('2026-10-28', 87),
      _w('2026-11-03', 86.5),
      _w('2026-11-08', 86.3), // Sunday, the same week as 3 Nov
      _w('2026-11-12', 86),
    ];

    test('weekly: one point per week at its last weigh-in day, the period '
        'Monday to Sunday, a photo joins its week', () {
      final g = photoTimelineGraph(weekly, [
        _p('wk1', _d(10, 6)),
        _p('gapless', _d(11, 10)),
      ]);
      expect(g.granularity, WeightTrendGranularity.weekly);
      expect([for (final p in g.points) p.x], [0, 7, 13, 21, 32, 36]);
      expect(g.points.first.y, 89.5, reason: 'the mean of 90 and 89');
      expect(g.points.first.day, _d(10, 7));
      expect(g.points.first.periodStart, _d(10, 5));
      expect(g.points.first.periodEnd, _d(10, 11));
      expect(g.points.first.photoIds, ['wk1']);
      expect(g.points.last.photoIds, ['gapless']);
      for (var i = 1; i < g.points.length; i++) {
        expect(g.points[i].x, greaterThan(g.points[i - 1].x));
      }
    });

    test('monthly: the period ends on the last day of the month', () {
      final g = photoTimelineGraph([
        _w('2026-01-15', 90),
        _w('2026-02-10', 89),
        _w('2026-03-05', 88),
        _w('2026-04-20', 87),
        _w('2026-05-11', 86),
        _w('2026-08-01', 85),
      ], [
        _p('june', _d(6, 20)), // a month with no weigh-in: a free ring
      ]);
      expect(g.granularity, WeightTrendGranularity.monthly);
      expect(g.points, hasLength(7));
      expect(g.points[1].periodStart, _d(2, 1));
      expect(g.points[1].periodEnd, _d(2, 28));
      final june = g.points[photoTimelinePointOfPhoto('june', g.points)];
      expect(june.day, _d(6, 20));
      expect(june.periodStart, _d(6, 1));
      expect(june.periodEnd, _d(6, 30));
    });

    test('fewer than two drawn points: no graph', () {
      expect(photoTimelineGraph(const [], [_p('a', _d(12, 1))]).points,
          isEmpty);
      expect(
          photoTimelineGraph([_w('2026-12-01', 80)], [_p('a', _d(12, 1))])
              .points,
          isEmpty);
      // Two rows on ONE day are one point.
      expect(
          photoTimelineGraph(
              [_w('2026-12-01', 80), _w('2026-12-01', 79.8)], const []).points,
          isEmpty);
    });

    test('the cursor: nearest point, a tie to the later, outside the range '
        'the first / last', () {
      final pts = photoTimelineGraph([
        _w('2026-12-01', 80),
        _w('2026-12-03', 79.5),
        _w('2026-12-10', 79),
      ], const []).points; // x 0, 2, 9
      expect(photoTimelineCursorAt(2, pts), 1);
      expect(photoTimelineCursorAt(0.9, pts), 0);
      expect(photoTimelineCursorAt(1.1, pts), 1);
      expect(photoTimelineCursorAt(1, pts), 1, reason: 'a tie: the later');
      expect(photoTimelineCursorAt(5.4, pts), 1);
      expect(photoTimelineCursorAt(5.6, pts), 2);
      expect(photoTimelineCursorAt(-40, pts), 0);
      expect(photoTimelineCursorAt(400, pts), 2);
      expect(photoTimelineCursorAt(3, const []), -1);
    });

    test('the point of a day: the period that contains it wins over a nearer '
        'neighbour; else the nearest, a tie to the later', () {
      final pts = photoTimelineGraph(weekly, const []).points;
      // Mon 9 Nov is one day after the previous week's point (Sun 8 Nov) and
      // three before its own week's (Thu 12 Nov): its own week wins.
      expect(pts[photoTimelinePointOfDay(_d(11, 9), pts)].day, _d(11, 12));
      expect(pts[photoTimelinePointOfDay(_d(10, 7), pts)].day, _d(10, 7));
      // Before every period, after every period: the nearest.
      expect(photoTimelinePointOfDay(_d(9, 1), pts), 0);
      expect(photoTimelinePointOfDay(_d(12, 25), pts), pts.length - 1);

      final daily = photoTimelineGraph([
        _w('2026-12-01', 80),
        _w('2026-12-03', 79.5),
        _w('2026-12-10', 79),
      ], const []).points;
      expect(photoTimelinePointOfDay(_d(12, 3), daily), 1);
      expect(photoTimelinePointOfDay(_d(12, 2), daily), 1,
          reason: 'one day from each: the later');
      expect(photoTimelinePointOfDay(_d(12, 5), daily), 1);
      expect(photoTimelinePointOfDay(_d(12, 8), daily), 2);
      expect(photoTimelinePointOfDay(_d(12, 3), const []), -1);
    });

    test('the one photo conversion keeps every field', () {
      final out = weightTrendPhotosOf([_p('a', _d(12, 3), kg: 79.3)]).single;
      expect(out.id, 'a');
      expect(out.day, _d(12, 3));
      expect(out.takenAt, _d(12, 3).add(const Duration(hours: 6)));
      expect(out.weightKg, 79.3);
    });
  });
}
