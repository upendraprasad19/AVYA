/// IST (Asia/Kolkata, UTC+5:30) date/time helpers.
///
/// All "today" / "this week" / "calendar" logic in the app derives
/// from IST per CLAUDE.md §4.5 + apk-test-6 spec §3.1. Use these
/// helpers — never hand-roll `toUtc().add(Duration(hours: 5, ...))`.
library;

const Duration _istOffset = Duration(hours: 5, minutes: 30);

// ── Test / dev-only clock override ───────────────────────────────────
//
// The dev panel (kDebugMode-gated) and the headless year-sim harness need
// to fast-forward "now" to exercise multi-month progression (rank
// promotions, phase rollovers) without waiting real time. The override
// replaces the WALL clock (the thing that plays the role of
// `DateTime.now()`), NOT `istNow()` — day-key call sites do
// `istDateStr(DateTime.now())`, and feeding an already-IST value back into
// `istDateStr` would double-apply the offset (the Test #11.1 double-shift
// bug). Production (release) builds can NEVER override: the setter is a
// no-op when compiled with `dart.vm.product`.
const bool _isReleaseBuild = bool.fromEnvironment('dart.vm.product');

DateTime Function()? _clockOverride;

/// Replace the wall clock read by [istNow] / [istTodayStr]. DEBUG/TEST
/// ONLY — a no-op in release builds. [clock] returns the desired "device
/// now" (it is converted to IST as usual). Call [resetTestClock] to
/// restore the real system clock.
void setTestClock(DateTime Function() clock) {
  if (_isReleaseBuild) return;
  _clockOverride = clock;
}

/// Freeze "now" at [fixedNow] (convenience over [setTestClock]).
void setTestClockTo(DateTime fixedNow) => setTestClock(() => fixedNow);

/// Restore the real system clock. Always safe to call.
void resetTestClock() {
  _clockOverride = null;
}

/// Whether a test/dev clock override is currently active.
bool get isTestClockActive => _clockOverride != null;

/// The current wall-clock instant (device-local semantics), honoring any
/// active test override. Internal seam — prefer [istNow] / [istTodayStr].
DateTime _wallNow() {
  final o = _clockOverride;
  return o != null ? o() : DateTime.now();
}

/// Public, seam-aware replacement for `DateTime.now()`.
///
/// Returns the device wall-clock instant, honoring an active
/// [setTestClock] override. In RELEASE builds the override can never be
/// set (the setter is a no-op when `dart.vm.product` is true), so this is
/// **byte-for-byte identical to `DateTime.now()` in production**.
///
/// Time-dependent reads that decide "what is today" for calendar / phase /
/// streak / rank logic MUST call this instead of `DateTime.now()` so the
/// dev-panel time-travel + the year-sim harness can fast-forward the
/// calendar in a single place. Adopted 2026-05-31 (seam-coverage gap:
/// schedule phase-expiry, rank weeks-since-signup, and streak walk-back
/// previously read the raw system clock and ignored the seam).
DateTime nowWall() => _wallNow();

/// The current time as IST wall-clock COMPONENTS (year..second read as IST).
///
/// The value is UTC-FLAGGED (`isUtc` is true) and is NOT the current instant:
/// it is the instant plus 5:30. Read its components; never pass it to
/// [istDateStr] / [istDateOf] / [istMidnight] or into a WriteService `date:`
/// argument, which apply the IST shift again (the double shift, OI-494,
/// diagnoses fe579a / 4f9b2e: from 18:30 IST it yields tomorrow on every
/// device). For a date key use [istTodayStr] or `istDateStr(nowWall())`.
DateTime istNow() {
  return _wallNow().toUtc().add(_istOffset);
}

/// IST date string (`YYYY-MM-DD`) for "today", honoring the test clock.
/// Day-key call sites should prefer this over `istDateStr(DateTime.now())`
/// so the dev panel / year-sim can fast-forward the calendar in one place.
String istTodayStr() => istDateStr(_wallNow());

/// Returns the IST wall-clock equivalent of [t].
///
/// If [t] is UTC: shifts forward by +5:30.
/// If [t] is local (device): converts to UTC first, then shifts.
DateTime istDateOf(DateTime t) {
  return t.toUtc().add(_istOffset);
}

/// Returns the IST date as a `YYYY-MM-DD` string. Stable for use
/// as a Hive key / Supabase DATE column / calendar bucket.
String istDateStr(DateTime t) {
  final ist = istDateOf(t);
  final y = ist.year.toString().padLeft(4, '0');
  final m = ist.month.toString().padLeft(2, '0');
  final d = ist.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// The IST date and time of [t] as `YYYY-MM-DD HH:mm` (24 h), built from the
/// same shift as [istDateStr]. For text a reader is shown (the coach's
/// `recent_actions[].at_ist`, OI-538 Landing 3c), never a key.
String istDateTimeStr(DateTime t) {
  final ist = istDateOf(t);
  final h = ist.hour.toString().padLeft(2, '0');
  final min = ist.minute.toString().padLeft(2, '0');
  return '${istDateStr(t)} $h:$min';
}

/// The instant to hand an IST-keyed writer for the IST day [dateStr]
/// (`YYYY-MM-DD`): UTC midnight of that calendar day, so [istDateStr] of the
/// result is [dateStr] on a device in any time zone. `DateTime.parse(dateStr)`
/// is device-local midnight, which is the PREVIOUS IST day on a device east of
/// IST (diagnoses `e8f4a3` finding 10, `7c2e91`). Null when [dateStr] is not
/// three integer parts, or is not a real calendar day (`2026-13-45`,
/// `2026-02-30`: `DateTime.utc` would roll those over to ANOTHER day).
DateTime? utcDateOfIstDateStr(String dateStr) {
  final parts = dateStr.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  final day = DateTime.utc(y, m, d);
  // Month catches a month out of range (13 -> January), day a day out of
  // range (30 Feb -> 2 Mar, day 366 -> 1 Jan of the next year).
  if (day.month != m || day.day != d) return null;
  return day;
}

/// IST midnight (00:00:00) of the date containing [t].
DateTime istMidnight(DateTime t) {
  final ist = istDateOf(t);
  return DateTime(ist.year, ist.month, ist.day);
}

/// IST midnight UTC equivalent — useful for storing Postgres TIMESTAMPTZ
/// values that should round-trip correctly. Returns the UTC instant
/// corresponding to IST 00:00 of the date containing [t].
DateTime istMidnightUtc(DateTime t) {
  final mid = istMidnight(t);
  // mid is naive-IST; convert back: IST midnight = UTC (midnight - 5:30)
  return DateTime.utc(mid.year, mid.month, mid.day).subtract(_istOffset);
}

/// Monday of the IST calendar week containing [t]. Time component
/// is 00:00:00 (the Monday's IST midnight).
DateTime mondayOfIst(DateTime t) {
  final ist = istMidnight(t);
  // DateTime.weekday: Monday=1, ..., Sunday=7
  final daysFromMonday = ist.weekday - 1;
  return ist.subtract(Duration(days: daysFromMonday));
}

/// Monday of the IST week containing [t] as a `YYYY-MM-DD` key. Formats the
/// COMPONENTS of [mondayOfIst]'s naive result directly: passing that value
/// through `formatDateKey` / `istDateStr` would convert the instant a second
/// time and be one day early east of IST (freeze-order-d1, plan-review round 5).
/// The ONE Monday key for the weekly streak-freeze credit and the streak walk.
String istMondayKey(DateTime t) {
  final m = mondayOfIst(t);
  final y = m.year.toString().padLeft(4, '0');
  final mo = m.month.toString().padLeft(2, '0');
  final d = m.day.toString().padLeft(2, '0');
  return '$y-$mo-$d';
}

/// Monday (`YYYY-MM-DD`) of the IST Mon–Sun week holding the IST date string
/// [istDate] (OI-390). UTC calendar arithmetic on the date parts, so it is the
/// same in every device zone — never `mondayOfIst(DateTime.parse(istDate))`,
/// which parses to local midnight and shifts the week east of IST. Returns null
/// when [istDate] does not start with `YYYY-MM-DD`.
String? istWeekMondayOf(String istDate) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(istDate);
  if (m == null) return null;
  final day = DateTime.utc(
      int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final monday = day.subtract(Duration(days: day.weekday - 1));
  final y = monday.year.toString().padLeft(4, '0');
  final mo = monday.month.toString().padLeft(2, '0');
  final d = monday.day.toString().padLeft(2, '0');
  return '$y-$mo-$d';
}

/// Sunday of the IST calendar week containing [t]. Time component
/// is 00:00:00 (the Sunday's IST midnight).
DateTime sundayOfIst(DateTime t) {
  return mondayOfIst(t).add(const Duration(days: 6));
}

/// True if both timestamps fall on the same IST calendar date.
bool isSameIstDate(DateTime a, DateTime b) {
  return istDateStr(a) == istDateStr(b);
}

/// True when the ISO-8601 instant [iso] falls on the IST calendar date
/// [istDay] (`YYYY-MM-DD`). OI-502: a coach row's `created_at` has been UTC
/// (`Z`) since 2026-09-27, and a restored one carries `+00:00`, so its own
/// leading date is the UTC date; between 00:00 and 05:30 IST that is the
/// previous day, and a `startsWith(istDay)` test misses the row. The instant
/// is converted to IST first. A zone-less (pre-2026-09-27) string is read as
/// this device's local clock, as `DateTime.parse` does. Empty or unparseable:
/// false.
bool isIsoOnIstDay(String? iso, String istDay) {
  if (iso == null || iso.isEmpty) return false;
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return false;
  return istDateStr(parsed) == istDay;
}
