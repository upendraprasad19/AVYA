// OI-538 Landing 3b (N9): the ONE list of the user's weigh-ins. Home's weight
// chart (`WeightHistoryNotifier`), the weight-log sheet's last weight and the
// coach snapshot (`latest_weight`) all call [weightEntriesOf].

/// One weigh-in: an IST day key and the weight in kg.
class WeightEntryData {
  final String date;
  final double weight;
  const WeightEntryData({required this.date, required this.weight});
}

/// Every weigh-in in the health box, oldest first.
///
/// A row counts when it is a `weight_log` OR carries a `weight_kg`, with a
/// positive weight and a non-empty date (`logWeight` refuses a weight of 0 or
/// less, so such a row is never a real weigh-in). Order: date, then `updated_at_ms`,
/// then `created_at`, then the Hive key, so of two rows on one day the one
/// written later is LAST (the chart's latest point and the coach's
/// `current_kg`). A list sort alone is not stable in Dart, and box order is
/// not an order.
List<WeightEntryData> weightEntriesOf(Map<dynamic, dynamic> healthBoxMap) {
  final rows = <({
    String date,
    double weight,
    num updatedAtMs,
    String createdAt,
    String key,
  })>[];
  for (final e in healthBoxMap.entries) {
    final raw = e.value;
    if (raw is! Map) continue;
    if (raw['type'] != 'weight_log' && raw['weight_kg'] == null) continue;
    final date = raw['date'] is String ? raw['date'] as String : '';
    final w = raw['weight_kg'];
    final weight = w is num ? w.toDouble() : null;
    if (weight == null || weight <= 0 || date.isEmpty) continue;
    rows.add((
      date: date,
      weight: weight,
      updatedAtMs: raw['updated_at_ms'] is num ? raw['updated_at_ms'] as num : 0,
      createdAt: raw['created_at'] is String ? raw['created_at'] as String : '',
      key: e.key.toString(),
    ));
  }
  rows.sort((a, b) {
    var c = a.date.compareTo(b.date);
    if (c != 0) return c;
    c = a.updatedAtMs.compareTo(b.updatedAtMs);
    if (c != 0) return c;
    c = a.createdAt.compareTo(b.createdAt);
    if (c != 0) return c;
    return a.key.compareTo(b.key);
  });
  return [
    for (final r in rows) WeightEntryData(date: r.date, weight: r.weight),
  ];
}
