// OI-598 (rule 25, coach and app use one rule; founder decision 2026-12-16): who is warned that a streak is at
// risk. The 8 pm streak-guardian push and the app's "streak at risk" coach notice (lib/features/ai_coach/services/
// streak_risk_rule.dart `streakRiskEligible`) start at the SAME live streak of 7 days. Before, the push needed 2+
// finished streak weeks and the notice 3+, so the two disagreed and both left out new users.
// Pinned by testdata/streak_risk_fixture.json, which test/contracts/streak_risk_parity_test.dart reads too.

/// The smallest live streak, in days, that is warned.
export const STREAK_RISK_MIN_DAYS = 7;

/// True when a live streak of `streakDays` days is worth a "streak at risk" warning.
export function streakRiskEligible(streakDays: number): boolean {
  return Number.isFinite(streakDays) && streakDays >= STREAK_RISK_MIN_DAYS;
}
