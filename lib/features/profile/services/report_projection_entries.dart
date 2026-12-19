// The weigh-in days of the Reports weight card's chosen range, in the shape
// the projection sentence reads (OI-645 part A2, plan
// docs/plans/web-obs-reports-weight-graph.md). Pure.
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

/// `{'date': 'YYYY-MM-DD', 'weight_kg': w}` per day of [inRange], in its
/// order (oldest first). `day` is a UTC midnight, so `istDateStr` (UTC plus
/// 5:30, no device zone read) names that same calendar day on every device.
List<Map<String, dynamic>> reportProjectionEntries(
        List<WeightTrendDayPoint> inRange) =>
    [
      for (final p in inRange)
        {
          'date': istDateStr(p.day),
          'weight_kg': p.weight,
        },
    ];
