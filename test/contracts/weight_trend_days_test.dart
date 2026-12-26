// OI-645 (founder decision W2, 2026-12-07): every range of the weight graph
// draws every real weigh-in day. There is no averaged point. Replaces
// weight_trend_buckets_test.dart (the weekly / monthly average rule, D7).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

WeightTrendPoint _p(String date, double w) =>
    WeightTrendPoint(date: date, weight: w);

void main() {
  group('weightTrendDays', () {
    test('one point per weigh-in day, in order, with the real weights', () {
      final days = weightTrendDays([
        _p('2026-12-01', 80.4),
        _p('2026-12-03', 79.9),
        _p('2026-12-07', 79.2),
      ]);
      expect([for (final d in days) d.day], [
        DateTime.utc(2026, 12, 1),
        DateTime.utc(2026, 12, 3),
        DateTime.utc(2026, 12, 7),
      ]);
      expect([for (final d in days) d.weight], [80.4, 79.9, 79.2]);
    });

    test('a same-day pair keeps the LATER row', () {
      final days = weightTrendDays([
        _p('2026-12-01', 80.4),
        _p('2026-12-01', 80.1),
        _p('2026-12-02', 80.0),
      ]);
      expect([for (final d in days) d.weight], [80.1, 80.0]);
    });

    test('a date with a time is its day; an unreadable date is skipped', () {
      final days = weightTrendDays([
        _p('2026-12-01T22:10:00', 80.4),
        _p('garbage', 1),
        _p('2026-12-02', 80.0),
      ]);
      expect(days, hasLength(2));
      expect(days.first.day, DateTime.utc(2026, 12, 1));
    });

    test('empty in, empty out', () {
      expect(weightTrendDays(const []), isEmpty);
    });
  });

  group('every range draws every weigh-in day of its window', () {
    // 400 consecutive days ending 2026-12-07; day i weighs 90 - i / 100.
    final end = DateTime.utc(2026, 12, 7);
    final all = [
      for (var i = 399; i >= 0; i--)
        _p(_d(end.subtract(Duration(days: i))), 70 + i / 100),
    ];
    // range -> window in days (null = All).
    const windows = <String, int?>{
      '1W': 7, '1M': 30, '3M': 90, '6M': 180, '1Y': 365, 'All': null,
    };
    for (final e in windows.entries) {
      test('${e.key}: no averaging', () {
        final w = e.value;
        final days = weightTrendDays(
            weightTrendWindow(all, w == null ? null : Duration(days: w)));
        // The window's days (cutoff inclusive) plus the one carried in.
        final expected = w == null ? 400 : w + 2;
        expect(days, hasLength(expected));
        // Consecutive days, each its own real weight (an average of two or
        // more days could not equal any single day's value here).
        for (var i = 1; i < days.length; i++) {
          expect(days[i].day.difference(days[i - 1].day).inDays, 1);
        }
        expect(days.last.weight, 70.0);
        expect(days.first.weight, closeTo(70 + (expected - 1) / 100, 1e-9));
      });
    }
  });

  group('weightTrendTooltipText', () {
    test('the real weight and the date with its year; never "avg"', () {
      final text = weightTrendTooltipText(WeightTrendDayPoint(
          day: DateTime.utc(2026, 8, 12), weight: 78.44));
      expect(text, '78.4 kg\n12 Aug 2026');
      expect(text.contains('avg'), isFalse);
    });
  });
}
