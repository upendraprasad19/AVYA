// A strict IST day key. Moved unchanged from
// lib/features/nutrition/services/nutrition_history.dart (OI-538 Landing
// 4e-ii-a2-i) so the weight-change rule in lib/core/utils/weight_change.dart can
// use it without lib/core importing a feature; nutrition_history.dart re-exports
// it, so its callers are unchanged.

/// A strict `yyyy-MM-dd` day key -> a UTC calendar date, or null. Exactly ten
/// characters, `-` separators, and a real calendar date (`2026-13-45` and
/// `2026-11-25T10:00` are not day keys): the shape every writer produces and
/// the only one `totalMacrosForDate` can match.
DateTime? parseDayKey(String key) {
  if (key.length != 10 || key[4] != '-' || key[7] != '-') return null;
  final y = int.tryParse(key.substring(0, 4));
  final m = int.tryParse(key.substring(5, 7));
  final d = int.tryParse(key.substring(8, 10));
  if (y == null || m == null || d == null) return null;
  final date = DateTime.utc(y, m, d);
  if (date.year != y || date.month != m || date.day != d) return null;
  return date;
}

/// A UTC calendar date -> its `yyyy-MM-dd` day key (the inverse of
/// [parseDayKey]). Moved unchanged from
/// lib/features/nutrition/services/nutrition_history.dart (AS1b, OI-703), which
/// re-exports it.
String dayKeyOf(DateTime utcDate) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${utcDate.year}-${p(utcDate.month)}-${p(utcDate.day)}';
}
