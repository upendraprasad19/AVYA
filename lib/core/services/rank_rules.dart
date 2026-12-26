// The app's rank inputs as pure functions (OI-538 Landing 4b-i, plan
// docs/plans/2026-12-01-coach-parity-l4.md "4b"). The server ports them in
// supabase/functions/_shared/rank_engine.ts (`daysSinceLastWorkoutIst`,
// `rankServiceDaysOf`); both sides run the fixtures
// supabase/functions/_shared/testdata/rank_gap_fixture.json and
// rank_weeks_fixture.json.

import 'package:icanbefitter/core/utils/ist_date.dart';

import 'rank_ladder_data.dart';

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

/// The rank chip's time to the next rank (OI-538 Landing 4b-ii-a): the weeks
/// term `weeksOut * 7` and the streak term `ceil(streakOut * 1.75)` (each only
/// when that gate is still open), the larger of the two, capped at 365.
/// `capped` says the uncapped value was above 365; 365 is reachable only as the
/// cap (weeks terms are multiples of 7, the largest streak term is
/// `ceil(50 * 1.75)` = 88). Null when both terms are met or the rank has
/// neither gate. `RankService.getNextRank` (the chip) and the coach snapshot
/// both call it; `rank_eta_fixture.json` pins it on both sides.
({int days, bool capped})? nextRankEta({
  required String nextCode,
  required int weeksSinceSignup,
  required int streakDays,
}) {
  final gate = kRankGates[nextCode];
  if (gate == null) return null;
  int? daysOut;
  if (gate.minWeeksSinceSignup != null) {
    final weeksOut = gate.minWeeksSinceSignup! - weeksSinceSignup;
    if (weeksOut > 0) daysOut = weeksOut * 7;
  }
  if (gate.streakAtLeast != null) {
    final streakOut = gate.streakAtLeast! - streakDays;
    if (streakOut > 0) {
      final streakTerm = (streakOut * 1.75).ceil();
      daysOut = (daysOut == null || streakTerm > daysOut) ? streakTerm : daysOut;
    }
  }
  if (daysOut == null) return null;
  return (days: daysOut > 365 ? 365 : daysOut, capped: daysOut > 365);
}

/// The order an open non-time gate is named in when nothing else binds.
const List<String> kRankBindingGateOrder = [
  'total_workouts',
  'deployments',
  'gap',
  'completion',
];

/// What holds the next rank back (OI-538 Landing 4b-ii-a). [weeksOut] and
/// [streakOut] are clamped non-negative (0 when that gate is absent or met);
/// [hasEta] is `nextRankEta(...) != null`. With an ETA: `weeks` when the weeks
/// term is at least the streak term (the ETA's own two terms; a tie is
/// `weeks`), else `streak_days`. Without one: the first open gate in
/// [kRankBindingGateOrder], else null (nothing binds).
String? nextRankBindingConstraint({
  required int weeksOut,
  required int streakOut,
  required List<String> otherGatesOpen,
  required bool hasEta,
}) {
  if (hasEta) {
    return weeksOut * 7 >= (streakOut * 1.75).ceil() ? 'weeks' : 'streak_days';
  }
  for (final g in kRankBindingGateOrder) {
    if (otherGatesOpen.contains(g)) return g;
  }
  return null;
}

/// The coach's word for the promotion write guard's reason
/// (`RankEvaluationInputs.skipReason`): `stamp_absent` stays, the longer
/// `restore_unsettled_no_last_workout` (the telemetry string) reads
/// `restore_unsettled`. Null = the guard does not hold.
String? inputsNotReadyReasonOf(String? skipReason) {
  switch (skipReason) {
    case null:
      return null;
    case 'stamp_absent':
      return 'stamp_absent';
    case 'restore_unsettled_no_last_workout':
      return 'restore_unsettled';
    default:
      return skipReason;
  }
}
