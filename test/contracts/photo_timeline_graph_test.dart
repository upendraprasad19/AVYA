// Weight photo timeline, slice 2b-ii PR A (docs/plans/weight-photo-viewer-graph.md,
// section 3.1): the points of the viewer's graph and the cursor rules. Pure.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_graph.dart';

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
    test('one point per weigh-in day, a photo on a day joins its point, '
        'photo-only days get points between and after, a photo before the '
        'first point has no point', () {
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
      expect([for (final d in g.days) d.day],
          [_d(12, 1), _d(12, 3), _d(12, 10)]);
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
      expect([for (final m in g.markers) m.dayIndex], [1, null, null]);
    });

    test('a long history is still one point per weigh-in day (no averages, '
        'OI-645)', () {
      // 400 consecutive days: the old rule drew about 13 monthly averages.
      final start = DateTime.utc(2025, 11, 1);
      String key(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
          '${t.month.toString().padLeft(2, '0')}-'
          '${t.day.toString().padLeft(2, '0')}';
      final g = photoTimelineGraph([
        for (var i = 0; i < 400; i++)
          _w(key(start.add(Duration(days: i))), 90 - i / 100),
      ], const []);
      expect(g.points, hasLength(400));
      expect(g.points[137].y, closeTo(90 - 1.37, 1e-9));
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

    test('the point of a day: that day\'s own point, else the nearest, a tie '
        'to the later', () {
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
      expect(photoTimelinePointOfDay(_d(9, 1), daily), 0);
      expect(photoTimelinePointOfDay(_d(12, 25), daily), 2);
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
