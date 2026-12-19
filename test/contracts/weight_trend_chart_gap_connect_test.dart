import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

/// Behavioral test for the lone-dot fix (diagnose e1c6a9): `weightTrendWindow`
/// must carry the last pre-window point into the series so a weigh-in after a
/// multi-day gap draws a CONNECTING LINE, not an isolated dot.
void main() {
  group('weightTrendWindow carry-forward', () {
    test('a lone in-window weigh-in after a gap carries the prior point in '
        '→ >=2 points (a connecting line)', () {
      final entries = [
        const WeightTrendPoint(date: '2026-05-03', weight: 77.0),
        const WeightTrendPoint(date: '2026-05-21', weight: 77.5),
        const WeightTrendPoint(date: '2026-06-02', weight: 79.7),
      ];
      // 7-day window anchored at the latest (06-02): only 06-02 is in-window.
      final shown = weightTrendWindow(entries, const Duration(days: 7));
      expect(shown.length, greaterThanOrEqualTo(2),
          reason: 'post-gap weigh-in must connect to history, not lone-dot');
      expect(shown.first.date, '2026-05-21',
          reason: 'the last pre-window point is carried forward as the anchor');
      expect(shown.last.date, '2026-06-02');
      // Proportional spacing: the two points are ~12 days apart (not adjacent).
      final gapDays = DateTime.parse(shown.last.date)
          .difference(DateTime.parse(shown.first.date))
          .inDays;
      expect(gapDays, 12);
    });

    test('null window returns all points, sorted ascending', () {
      final shown = weightTrendWindow([
        const WeightTrendPoint(date: '2026-06-02', weight: 79.7),
        const WeightTrendPoint(date: '2026-05-03', weight: 77.0),
      ], null);
      expect(shown.map((e) => e.date).toList(), ['2026-05-03', '2026-06-02']);
    });

    test('single-ever weigh-in returns one point (nothing to connect to)', () {
      final shown = weightTrendWindow(
          [const WeightTrendPoint(date: '2026-06-02', weight: 79.7)],
          const Duration(days: 7));
      expect(shown.length, 1);
    });

    test('drops unparseable dates', () {
      final shown = weightTrendWindow([
        const WeightTrendPoint(date: 'not-a-date', weight: 50),
        const WeightTrendPoint(date: '2026-06-02', weight: 79.7),
      ], null);
      expect(shown.length, 1);
      expect(shown.first.date, '2026-06-02');
    });

    // Slice 2a (docs/plans/weight-graph-density.md): "the later row of a
    // same-day pair" must be defined. `List.sort` is stable only up to ~32
    // elements, so the fixture is larger and arrives in reverse date order.
    test('a same-day pair keeps its input order (stable sort)', () {
      final entries = <WeightTrendPoint>[];
      for (var day = 28; day >= 1; day--) {
        final d = '2026-05-${day.toString().padLeft(2, '0')}';
        entries.add(WeightTrendPoint(date: d, weight: 1)); // first row
        entries.add(WeightTrendPoint(date: d, weight: 2)); // later row
      }
      for (final window in [null, const Duration(days: 90)]) {
        final shown = weightTrendWindow(entries, window);
        expect(shown, hasLength(56));
        for (var i = 0; i < shown.length; i += 2) {
          expect(shown[i].date, shown[i + 1].date);
          expect([shown[i].weight, shown[i + 1].weight], [1, 2],
              reason: 'pair ${shown[i].date} window $window');
        }
      }
    });
  });
}
