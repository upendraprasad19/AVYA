// Weight photo timeline, slice 2a (docs/plans/weight-graph-density.md, D7):
// the Home weight graph draws weekly / monthly AVERAGE points on long ranges.
// Pure functions, hand-written expectations.
//
// Calendar anchors used below: 2026-11-30, 2026-12-07, 2026-12-28 and
// 2027-03-08 are Mondays; 2026-12-06 and 2027-01-03 are Sundays.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

WeightTrendPoint _p(String d, double w) => WeightTrendPoint(date: d, weight: w);

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// [n] consecutive days from [from], weights w0, w0+step, ...
List<WeightTrendPoint> _run(DateTime from, int n,
        {double w0 = 80, double step = 0}) =>
    [
      for (var i = 0; i < n; i++)
        _p(_d(from.add(Duration(days: i))), w0 + step * i),
    ];

const _daily = WeightTrendGranularity.daily;
const _weekly = WeightTrendGranularity.weekly;
const _monthly = WeightTrendGranularity.monthly;

void main() {
  group('weightTrendGranularityFor', () {
    test('each chip asks for its granularity', () {
      const none = <WeightTrendPoint>[];
      expect(weightTrendGranularityFor('1W', none), _daily);
      expect(weightTrendGranularityFor('1M', none), _daily);
      expect(weightTrendGranularityFor('3M', none), _weekly);
      expect(weightTrendGranularityFor('6M', none), _weekly);
      expect(weightTrendGranularityFor('1Y', none), _monthly);
    });

    test('All goes by the span of the whole series', () {
      WeightTrendGranularity all(String last) => weightTrendGranularityFor(
          'All', [_p('2026-01-01', 80), _p(last, 79)]);
      expect(all('2026-02-01'), _daily, reason: '31 days');
      expect(all('2026-02-02'), _weekly, reason: '32 days');
      expect(all('2026-07-03'), _weekly, reason: '183 days');
      expect(all('2026-07-04'), _monthly, reason: '184 days');
    });

    test('All with no points or one point is daily', () {
      expect(weightTrendGranularityFor('All', const []), _daily);
      expect(weightTrendGranularityFor('All', [_p('2026-01-01', 80)]), _daily);
    });
  });

  group('weightTrendBuckets weekly', () {
    test('a Sunday and the Monday after it are different weeks', () {
      final b = weightTrendBuckets(
          [_p('2026-12-06', 80), _p('2026-12-07', 78)], _weekly);
      expect(b, hasLength(2));
      expect(b[0].periodStart, DateTime.utc(2026, 11, 30));
      expect(b[0].weight, 80);
      expect(b[1].periodStart, DateTime.utc(2026, 12, 7));
      expect(b[1].weight, 78);
    });

    test('the mean of the week, at = its last weigh-in day, count = days', () {
      final b = weightTrendBuckets([
        _p('2026-11-30', 80),
        _p('2026-12-02', 79),
        _p('2026-12-05', 78.3),
      ], _weekly);
      expect(b, hasLength(1));
      expect(b.single.weight, closeTo(79.1, 1e-9));
      expect(b.single.at, DateTime.utc(2026, 12, 5));
      expect(b.single.periodStart, DateTime.utc(2026, 11, 30));
      expect(b.single.count, 3);
    });

    test('the week across the year end is one bucket', () {
      final b = weightTrendBuckets([
        _p('2026-12-28', 80),
        _p('2026-12-31', 79),
        _p('2027-01-03', 78),
        _p('2027-01-04', 70),
      ], _weekly);
      expect(b, hasLength(2));
      expect(b[0].count, 3);
      expect(b[0].weight, closeTo(79, 1e-9));
      expect(b[0].periodStart, DateTime.utc(2026, 12, 28));
      expect(b[1].periodStart, DateTime.utc(2027, 1, 4));
    });

    test('a week with one weigh-in is that weigh-in', () {
      final b = weightTrendBuckets([_p('2026-12-09', 77.7)], _weekly);
      expect(b.single.weight, 77.7);
      expect(b.single.count, 1);
      expect(b.single.at, DateTime.utc(2026, 12, 9));
    });

    test('the mean is over DAYS: a same-day pair counts once, as its later row',
        () {
      final b = weightTrendBuckets([
        _p('2026-12-01', 80),
        _p('2026-12-01', 78),
        _p('2026-12-02', 79),
      ], _weekly);
      expect(b.single.count, 2);
      expect(b.single.weight, closeTo(78.5, 1e-9),
          reason: 'mean of 78 (the later Tuesday row) and 79; a mean over '
              'rows would be 79.0');
    });

    test('a week holding a clock-change date groups by calendar date', () {
      // 8 to 14 Mar 2027 holds the US spring-forward Sunday. The function
      // never reads the device zone (zone independence is by construction;
      // this pins the calendar grouping of those dates).
      final b = weightTrendBuckets([
        ..._run(DateTime.utc(2027, 3, 8), 7),
        _p('2027-03-15', 70),
      ], _weekly);
      expect(b, hasLength(2));
      expect(b[0].count, 7);
      expect(b[0].at, DateTime.utc(2027, 3, 14));
      expect(b[1].periodStart, DateTime.utc(2027, 3, 15));
    });
  });

  group('weightTrendBuckets monthly', () {
    test('31 Jan and 1 Feb are different months; Dec and Jan too', () {
      final b = weightTrendBuckets([
        _p('2026-12-30', 82),
        _p('2027-01-02', 81),
        _p('2027-01-31', 80),
        _p('2027-02-01', 79),
      ], _monthly);
      expect([for (final x in b) x.periodStart], [
        DateTime.utc(2026, 12, 1),
        DateTime.utc(2027, 1, 1),
        DateTime.utc(2027, 2, 1),
      ]);
      expect(b[1].weight, closeTo(80.5, 1e-9));
      expect(b[1].at, DateTime.utc(2027, 1, 31));
      expect(b[1].count, 2);
    });
  });

  group('weightTrendBuckets daily and totals', () {
    test('daily is one bucket per weigh-in day; a same-day pair keeps the '
        'later row', () {
      final b = weightTrendBuckets([
        _p('2026-12-01', 80),
        _p('2026-12-01', 78),
        _p('2026-12-03', 79),
      ], _daily);
      expect(b, hasLength(2));
      expect(b[0].weight, 78);
      expect(b[0].at, DateTime.utc(2026, 12, 1));
      expect(b[0].periodStart, DateTime.utc(2026, 12, 1));
      expect(b[0].count, 1);
      expect(b[1].weight, 79);
    });

    test('empty in, empty out', () {
      for (final g in WeightTrendGranularity.values) {
        expect(weightTrendBuckets(const [], g), isEmpty);
      }
    });

    test('a date that does not parse is skipped; one the window accepts is '
        'kept (one parser, no silent drop)', () {
      final b = weightTrendBuckets([
        _p('garbage', 1),
        _p('2026-12-01T10:00:00', 80),
        _p('2026-12-02', 79),
      ], _daily);
      expect([for (final x in b) x.at],
          [DateTime.utc(2026, 12, 1), DateTime.utc(2026, 12, 2)]);
    });

    test('at is strictly increasing in every mode', () {
      final pts = [
        ..._run(DateTime.utc(2026, 1, 1), 400, step: -0.01),
        _p('2027-02-04', 75), // a same-day pair at the end
      ];
      for (final g in WeightTrendGranularity.values) {
        final b = weightTrendBuckets(pts, g);
        for (var i = 1; i < b.length; i++) {
          expect(b[i].at.isAfter(b[i - 1].at), isTrue, reason: '$g at $i');
        }
      }
    });
  });

  group('weightTrendPlot (the one decision a build draws from)', () {
    test('an averaged mode with at least 4 buckets is drawn', () {
      // 22 days from a Monday: 4 weeks (7 + 7 + 7 + 1).
      final plot =
          weightTrendPlot(_run(DateTime.utc(2026, 11, 30), 22), _weekly);
      expect(plot.granularity, _weekly);
      expect(plot.buckets, hasLength(4));
      expect(kWeightTrendMinAveragedBuckets, 4);
    });

    test('with 3 buckets it draws every weigh-in day instead', () {
      // 21 days from a Monday: 3 full weeks.
      final plot =
          weightTrendPlot(_run(DateTime.utc(2026, 11, 30), 21), _weekly);
      expect(plot.granularity, _daily);
      expect(plot.buckets, hasLength(21));
    });

    test('monthly follows the same rule', () {
      final three = [
        _p('2026-09-10', 82),
        _p('2026-10-10', 81),
        _p('2026-11-10', 80),
        _p('2026-11-20', 79),
      ];
      expect(weightTrendPlot(three, _monthly).granularity, _daily);
      expect(weightTrendPlot(three, _monthly).buckets, hasLength(4));
      final four = [_p('2026-08-10', 83), ...three];
      final plot = weightTrendPlot(four, _monthly);
      expect(plot.granularity, _monthly);
      expect(plot.buckets, hasLength(4));
      expect(plot.buckets.last.weight, closeTo(79.5, 1e-9));
    });

    test('daily requested stays daily', () {
      final plot =
          weightTrendPlot(_run(DateTime.utc(2026, 1, 1), 200), _daily);
      expect(plot.granularity, _daily);
      expect(plot.buckets, hasLength(200));
    });

    test('the carry-forward anchor and one weigh-in after a long gap stay 2 '
        'points (a line, never a lone dot)', () {
      final windowed = weightTrendWindow(
          [_p('2026-03-01', 82), _p('2026-12-02', 78)],
          const Duration(days: 90));
      final plot = weightTrendPlot(windowed, _weekly);
      expect(plot.granularity, _daily);
      expect(plot.buckets, hasLength(2));
    });

    test('an anchor in the same week as the in-window weigh-ins is averaged '
        'with them when the mode is drawn', () {
      // Anchor Mon 31 Aug 2026, the window (90 days back from 30 Nov) starts
      // Tue 1 Sep: the anchor and 1 Sep share the first week.
      final entries = [
        _p('2026-08-31', 90),
        _p('2026-09-01', 80),
        ..._run(DateTime.utc(2026, 9, 7), 85),
      ];
      final windowed = weightTrendWindow(entries, const Duration(days: 90));
      expect(windowed.first.date, '2026-08-31');
      final plot = weightTrendPlot(windowed, _weekly);
      expect(plot.granularity, _weekly);
      expect(plot.buckets.first.count, 2);
      expect(plot.buckets.first.weight, closeTo(85, 1e-9));
    });
  });

  group('caption and tooltip text', () {
    test('caption per granularity', () {
      expect(weightTrendCaption(_daily), isNull);
      expect(weightTrendCaption(_weekly), 'WEEKLY AVERAGE');
      expect(weightTrendCaption(_monthly), 'MONTHLY AVERAGE');
    });

    test('tooltip per granularity', () {
      final week = weightTrendBuckets(
          [_p('2026-12-02', 78.44), _p('2026-12-05', 78.44)], _weekly).single;
      expect(weightTrendTooltipText(week, _weekly),
          'avg 78.4 kg\nWeek of 30 Nov');
      final month = weightTrendBuckets(
          [_p('2026-12-02', 79), _p('2026-12-05', 78)], _monthly).single;
      expect(weightTrendTooltipText(month, _monthly), 'avg 78.5 kg\nDec 2026');
      final day = weightTrendBuckets([_p('2026-12-07', 78.4)], _daily).single;
      expect(weightTrendTooltipText(day, _daily), '78.4 kg\n7 Dec');
    });
  });
}
