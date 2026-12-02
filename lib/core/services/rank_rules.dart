// The app's rank inputs as pure functions (OI-538 Landing 4b-i, plan
// docs/plans/2026-12-01-coach-parity-l4.md "4b"). The server ports them in
// supabase/functions/_shared/rank_engine.ts (`daysSinceLastWorkoutIst`,
// `rankServiceDaysOf`); both sides run the fixtures
// supabase/functions/_shared/testdata/rank_gap_fixture.json and
// rank_weeks_fixture.json.

import 'package:icanbefitter/core/utils/ist_date.dart';

final RegExp _kDateKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Ruling (e): whole IST days from the last workout day to today, both IST
/// date keys (`YYYY-MM-DD`). Null when the last day is absent, not exactly a
/// date key, not a real calendar day, or after today: null PASSES the MCPO gap
/// gate (`maxGapDays`). Never `DateTime.now().difference` (device-local).
int? daysSinceLastWorkoutIst(Object? lastKey, String todayKey) {
  if (lastKey is! String) return null;
  if (!_kDateKey.hasMatch(lastKey) || !_kDateKey.hasMatch(todayKey)) {
    return null;
  }
  final last = utcDateOfIstDateStr(lastKey);
  final today = utcDateOfIstDateStr(todayKey);
  if (last == null || today == null || last.isAfter(today)) return null;
  return today.difference(last).inDays;
}

/// The onboarding stamp (`profile['onboarding_completed_at']`) as an instant,
/// or null when it is absent, empty or not readable by `DateTime.tryParse`.
DateTime? rankStampOf(Object? onboardingAt) {
  // `DateTime.tryParse('')` is null too: an empty stamp reads as absent.
  return onboardingAt is String ? DateTime.tryParse(onboardingAt) : null;
}

/// Decision 2: whole days of service, from the onboarding stamp, else from the
/// account's `createdAt`; a future base reads 0. Null when neither is
/// readable. Weeks = days ~/ 7. The app never WRITES a promotion without a
/// readable stamp ([shouldSkipRankWrite]); `createdAt` serves display only.
int? rankServiceDaysOf(Object? onboardingAt, DateTime? createdAt, DateTime now) {
  final base = rankStampOf(onboardingAt) ?? createdAt;
  if (base == null) return null;
  final days = now.difference(base).inDays;
  return days < 0 ? 0 : days;
}

/// When the app may not write a promotion (R5-A1): with no readable stamp
/// (weeks from `createdAt` are larger than from the stamp, so louder; the
/// cron reads the cloud stamp), or while the restore is unsettled and the last
/// workout day is absent (null passes the gap gate, and the restore may still
/// bring it).
bool shouldSkipRankWrite({
  required bool stampAbsent,
  required bool restoreSettled,
  required bool lastWorkoutAbsent,
}) =>
    stampAbsent || (!restoreSettled && lastWorkoutAbsent);
