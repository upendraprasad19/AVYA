// lib/features/profile/services/maintain_as_of.dart
//
// The Maintain lines' "as of <date>" suffix and its two helpers. Pure: no widget
// import. Moved unchanged out of `widgets/weight_projection_callout.dart` (AS1b3,
// OI-711) so the goal forecast view can build the suffix without importing a
// widget file; the callout imports and re-exports this file, so its importers
// keep working.
import 'package:icanbefitter/core/copy/weight_callout_copy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// A Maintain line says "as of `date`" when the last weigh-in is MORE than this many
/// days old (founder 2026-11-19): the distance is true of that day, not of today.
const int kMaintainStaleAfterDays = 7;

/// A `YYYY-MM-DD` date key as a UTC calendar date (no clock, no zone, no DST), or
/// null for anything else: the pattern is anchored and the parsed date must round
/// trip, so `2026-02-31`, `20261118`, `2026-11-18T10:00:00` and ` 2026-11-18` are null.
/// (`DateTime.tryParse` is local and lenient, and rolls `2026-02-31` over to March.)
DateTime? parseDateKeyUtc(String key) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(key);
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final date = DateTime.utc(y, mo, d);
  if (date.year != y || date.month != mo || date.day != d) return null;
  return date;
}

/// The Maintain lines' staleness suffix: empty unless the last weigh-in
/// ([lastDateKey], an IST date key) is more than [kMaintainStaleAfterDays] days
/// before today's IST date. Today is `istDateStr(now)` (the one IST conversion; never
/// `istNow()`, which is already shifted), both days are compared as UTC calendar
/// dates so a DST zone cannot move the count, and a future or unreadable key draws no
/// suffix.
String maintainAsOfSuffix({required String lastDateKey, required DateTime now}) {
  final last = parseDateKeyUtc(lastDateKey);
  final today = parseDateKeyUtc(istDateStr(now));
  if (last == null || today == null) return '';
  if (today.difference(last).inDays <= kMaintainStaleAfterDays) return '';
  return WeightCalloutCopy.asOfSuffix(lastDay: last, today: today);
}
