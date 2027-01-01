import 'ist_date.dart';

/// The short month names, January first: `kMonthsShort[date.month - 1]`.
/// The one list in the app; each screen keeps its own order of day, month and
/// year around it (`scripts/check_ui_reuse.dart` counts any second list).
const List<String> kMonthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The short weekday names, Monday first: `kWeekdaysShort[date.weekday - 1]`.
const List<String> kWeekdaysShort = [
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
];

/// Format a [DateTime] as the IST 'yyyy-MM-dd' string key for Hive storage.
///
/// Used across workout, nutrition, and health modules for consistent
/// date-keyed Hive entries. Single source of truth — avoids duplicating
/// the same formatting logic in every repository and service.
///
/// **IST-aware (APK Test #12 / Task A-1).** Always converts the input
/// to IST (Asia/Kolkata, UTC+5:30) before extracting the date components.
/// This matches `WorkoutWriteService.istDateStr` (the writer side) so
/// reads via `formatDateKey` and writes via `istDateStr` agree on the
/// same key — even when the device is on a non-IST locale, even when
/// the input is a UTC DateTime, even at the IST midnight boundary.
///
/// Pre-Test-#12 implementation read `date.year/month/day` directly,
/// which gave UTC dates for UTC inputs and local-date for local inputs
/// — those didn't match IST keys around midnight. This caused the
/// "May 4 receipt shows May 5 exercises" bug observed in APK 11.1.
///
/// Examples:
///   formatDateKey(DateTime.utc(2026, 5, 4, 20))   → '2026-05-05'
///     (UTC 20:00 = IST 01:30 next day)
///   formatDateKey(DateTime(2026, 3, 31))           → '2026-03-31'
///     (local-time midnight → same date if device is on IST)
String formatDateKey(DateTime date) {
  return istDateStr(date);
}

/// The app's canonical `day_of_week` for a `yyyy-MM-dd` date string:
/// **0 = Monday … 6 = Sunday**. Returns null when [date] will not parse.
///
/// THE CANON, AND WHY IT NEEDED A SINGLE DEFINITION (OI-170, 2026-09-08).
/// Dart's `DateTime.weekday` is **1..7**, so every site that wants this value
/// has to remember to subtract one. Most did — `tool_dispatcher.dart:697`
/// (`destDate.weekday - 1; // 0=Mon..6=Sun`) and
/// `workout_schedule_read_service.dart:415` — and the readers assume it:
/// `train_provider.dart:619` and `:816` compute
/// `(week - 1) * 7 + day_of_week + 1` and render it as the `D<n>` badge.
///
/// Two sites did not. `sync_workout.dart` pushed raw `parsedDate.weekday`
/// (1..7) to the cloud and restored the wire value verbatim **after** the
/// `...existingMap` spread, so a correct local 0..6 was overwritten by a wrong
/// 1..7 on every round-trip: Monday of week 1 rendered `D2`, Sunday `D8`.
/// `hotel_workout_planner.dart:183` had the same off-by-one locally.
///
/// Deriving from the date rather than trusting a stored value is what makes the
/// restore self-healing — no migration is needed for rows already corrupted in
/// the cloud, because nothing reads the transmitted number any more.
int? dayOfWeekFromDate(String date) {
  final parsed = DateTime.tryParse(date);
  if (parsed == null) return null;
  return parsed.weekday - 1;
}

/// `HH:mm` of [t] on this device's own clock: the time a chat bubble shows
/// (OI-502). A UTC instant (a coach row's `created_at` since 2026-09-27) is
/// converted first; a local DateTime is unchanged. The device clock, not IST,
/// on purpose: it is what the status bar shows next to the bubble.
String chatClockLabel(DateTime t) {
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// The day over the first chat message of a day: "Today", "Yesterday", else
/// "Mon 28 Dec" (with the year when it is another one). On this device's own
/// clock, like [chatClockLabel] beside it.
String chatDayLabel(DateTime t, {required DateTime now}) {
  final d = t.toLocal();
  final n = now.toLocal();
  // Counted in UTC midnights, so a 23 or 25 hour day is still one day.
  final ago = DateTime.utc(n.year, n.month, n.day)
      .difference(DateTime.utc(d.year, d.month, d.day))
      .inDays;
  if (ago == 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  final year = d.year == n.year ? '' : ' ${d.year}';
  return '${kWeekdaysShort[d.weekday - 1]} ${d.day} ${kMonthsShort[d.month - 1]}$year';
}
