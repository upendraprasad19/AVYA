// Sick days (first month 3b, plan docs/plans/2026-12-29-first-month-3b-sick-days.md).
// Pure: IST dates as `YYYY-MM-DD`, schedule rows as plain maps.

import '../day_swap/day_swap_rules.dart';

/// The value of a schedule row's `reason` on a sick day. The server reads it
/// too (`_shared/strip_day.ts` `isMutedDay`).
const String kSickReason = 'sick';

/// One tap: today and the days after it.
const int kSickSpanDays = 3;

/// Protected days in any [kSickWindowDays] calendar days.
const int kSickProtectedFree = 7;
const int kSickProtectedPro = 21;
const int kSickWindowDays = 90;

int sickProtectedLimit({required bool isPro}) =>
    isPro ? kSickProtectedPro : kSickProtectedFree;

bool isSickRow(Map<dynamic, dynamic>? row) => row?['reason'] == kSickReason;

/// Which of [days] (ascending) keep the streak: a day does while fewer than
/// [limit] protected days, [used] and those before it, fall in the 90 days that
/// end with it.
Map<String, bool> protectedSickDays(
  List<String> days, {
  required Iterable<String> used,
  required int limit,
}) {
  final counted = {...used}..removeAll(days);
  final out = <String, bool>{};
  for (final day in days) {
    final from = DaySwapRules.addDays(day, -(kSickWindowDays - 1));
    final n = counted
        .where((d) => d.compareTo(from) >= 0 && d.compareTo(day) < 0)
        .length;
    if (out[day] = n < limit) counted.add(day);
  }
  return out;
}

/// The rest row of a protected sick day. What belongs to the date stays.
Map<String, dynamic> sickRestRow(Map<String, dynamic> row) => {
  ...DaySwapRules.identityOf(row),
  if (row['arranged_at_ms'] != null) 'arranged_at_ms': row['arranged_at_ms'],
  'type': 'rest',
  'status': 'rest',
  'workout_name': 'Rest Day',
  'exercises': <Map<String, dynamic>>[],
  'reason': kSickReason,
};

/// Whether [row] is what [sickRestRow] writes.
bool isSickRestRow(Map<String, dynamic>? row) =>
    row != null &&
    isSickRow(row) &&
    row['type'] == 'rest' &&
    row['status'] == 'rest';
