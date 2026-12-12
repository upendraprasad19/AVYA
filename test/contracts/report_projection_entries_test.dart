// OI-645 part A2 (plan docs/plans/web-obs-reports-weight-graph.md): the
// weigh-in days of the Reports card's range in the shape the projection
// sentence reads. Pure.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/report_projection_entries.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

void main() {
  test('one map per day, in order, a zero-padded date key and the weight', () {
    final out = reportProjectionEntries([
      WeightTrendDayPoint(day: DateTime.utc(2026, 3, 9), weight: 82.4),
      WeightTrendDayPoint(day: DateTime.utc(2026, 3, 29), weight: 81.0),
      WeightTrendDayPoint(day: DateTime.utc(2026, 12, 1), weight: 79.5),
    ]);
    expect(out, [
      {'date': '2026-03-09', 'weight_kg': 82.4},
      {'date': '2026-03-29', 'weight_kg': 81.0},
      {'date': '2026-12-01', 'weight_kg': 79.5},
    ]);
  });

  test('an empty range gives an empty list', () {
    expect(reportProjectionEntries(const []), isEmpty);
  });

  test('the key comes from istDateStr on the UTC-midnight day, no device '
      'zone read (presence only: this machine runs in IST, where a local '
      'conversion of a UTC midnight names the same day)', () {
    final src = File(
            'lib/features/profile/services/report_projection_entries.dart')
        .readAsStringSync();
    expect(src.contains("'date': istDateStr(p.day),"), isTrue);
    expect(src.contains('toLocal'), isFalse);
    expect(RegExp(r'\bDateTime\(').hasMatch(src), isFalse);
  });
}
