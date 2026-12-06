// Weight photo timeline, slice 3c (docs/plans/weight-photo-report-rings.md):
// the Reports weight chart's photo rings, pure rules.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/report_photo_rings.dart';

/// A photo taken at 10:00 IST on the given IST day.
PhotoTimelineEntry _photo(String id, int y, int m, int d) =>
    PhotoTimelineEntry(
      id: id,
      storagePath: 'u/$id.jpg',
      day: DateTime.utc(y, m, d),
      takenAt: DateTime.utc(y, m, d, 4, 30),
      weightKg: null,
    );

final _bar = LineChartBarData(spots: const [FlSpot(0, 1)]);

FlDotCirclePainter _painter(FlDotData d, int i) =>
    d.getDotPainter(FlSpot(i.toDouble(), 80), 0, _bar, i) as FlDotCirclePainter;

bool _shown(FlDotData d, int i) =>
    d.checkToShowDot(FlSpot(i.toDouble(), 80), _bar);

void main() {
  group('reportPhotoRingIndexes', () {
    test('the entries whose day has a photo', () {
      final dates = ['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-05'];
      final photos = [_photo('a', 2026, 12, 1), _photo('b', 2026, 12, 5)];
      expect(reportPhotoRingIndexes(dates, photos), {1, 3});
    });

    test('no photos, or no matching day: none', () {
      expect(reportPhotoRingIndexes(['2026-12-01'], const []), isEmpty);
      // A photo on a day with no weigh-in has no point on this chart.
      expect(reportPhotoRingIndexes(['2026-12-01'], [_photo('a', 2026, 12, 2)]),
          isEmpty);
      expect(reportPhotoRingIndexes(const [], [_photo('a', 2026, 12, 2)]),
          isEmpty);
    });

    test('two photos on one day: one index', () {
      expect(
          reportPhotoRingIndexes(['2026-12-01', '2026-12-02'],
              [_photo('a', 2026, 12, 1), _photo('b', 2026, 12, 1)]),
          {0});
    });

    test('two entries on one day: only the LAST gets the ring', () {
      expect(
          reportPhotoRingIndexes(
              ['2026-11-30', '2026-12-01', '2026-12-01', '2026-12-02'],
              [_photo('a', 2026, 12, 1)]),
          {2});
    });

    test('the day is the first ten characters, when they are a real day', () {
      final p = [_photo('a', 2026, 12, 1)];
      expect(reportPhotoRingIndexes(['2026-12-01T10:00:00'], p), {0});
      expect(reportPhotoRingIndexes(['2026-12-0'], p), isEmpty);
      expect(reportPhotoRingIndexes(['not-a-date!!'], p), isEmpty);
      expect(reportPhotoRingIndexes(['2026-13-45'], p), isEmpty);
      expect(reportPhotoRingIndexes([null, '', '2026-12-01'], p), {2});
    });

    test('forty entries (beyond the stable-sort range): the last of the day',
        () {
      final dates = [
        for (var i = 0; i < 38; i++)
          '2026-10-${(i % 28 + 1).toString().padLeft(2, '0')}',
        '2026-12-01',
        '2026-12-01',
      ];
      expect(reportPhotoRingIndexes(dates, [_photo('a', 2026, 12, 1)]), {39});
    });
  });

  group('reportWeightDotData', () {
    test('30 points, no ring: every dot, the small gold dot', () {
      final d = reportWeightDotData(30, const {});
      expect(d.show, isTrue);
      expect(_shown(d, 0), isTrue);
      expect(_shown(d, 29), isTrue);
      final p = _painter(d, 3);
      expect(p.radius, 3);
      expect(p.color, AppColors.accent);
      expect(p.strokeWidth, 1);
      expect(p.strokeColor, AppColors.bg);
    });

    test('31 points, no ring: no dots', () {
      final d = reportWeightDotData(31, const {});
      expect(d.show, isFalse);
      expect(_shown(d, 5), isFalse);
    });

    test('31 points and one ring: only that point, drawn as Home\'s ring',
        () {
      final d = reportWeightDotData(31, const {7});
      expect(d.show, isTrue);
      expect(_shown(d, 7), isTrue);
      expect(_shown(d, 6), isFalse);
      expect(_shown(d, 30), isFalse);
      final p = _painter(d, 7);
      expect(p.radius, 6);
      expect(p.color, AppColors.bg);
      expect(p.strokeWidth, 2.5);
      expect(p.strokeColor, AppColors.accent);
    });

    test('5 points with a ring: all shown, the ring on one', () {
      final d = reportWeightDotData(5, const {2});
      expect(d.show, isTrue);
      for (var i = 0; i < 5; i++) {
        expect(_shown(d, i), isTrue);
        expect(_painter(d, i).radius, i == 2 ? 6 : 3);
      }
    });

    test('the painter goes by its index argument', () {
      final d = reportWeightDotData(5, const {2});
      // The spot says 0, the index says 2: the ring.
      final p = d.getDotPainter(const FlSpot(0, 80), 0, _bar, 2)
          as FlDotCirclePainter;
      expect(p.radius, 6);
    });
  });
}
