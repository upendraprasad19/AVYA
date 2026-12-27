// OI-776: step sync is a switch of the phone. A new install starts with it off,
// and Android takes the permission back with the app. PURE.

import 'package:icanbefitter/core/utils/day_key.dart';

/// How old the last count may be for the app to bring the sync up by itself.
const int kHealthLapsedDays = 30;

/// Whether this account had step sync on and this phone was never asked.
///
/// [stored]: the phone's own switch, null while nobody touched it here (a user
/// who turned it off on this phone is left alone). [healthRows]: the account's
/// health rows, back from the cloud.
bool healthSyncLapsed({
  required Object? stored,
  required Iterable<dynamic> healthRows,
  required String todayKey,
}) {
  if (stored != null) return false;
  final today = parseDayKey(todayKey);
  if (today == null) return false;
  final from = dayKeyOf(today.subtract(const Duration(days: kHealthLapsedDays)));
  return healthRows.any((r) =>
      r is Map &&
      r['type'] == 'step_log' &&
      r['source'] == 'health_connect' &&
      r['date'] is String &&
      (r['date'] as String).compareTo(from) >= 0);
}
