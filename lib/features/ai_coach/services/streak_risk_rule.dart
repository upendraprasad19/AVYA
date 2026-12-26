// OI-598 (rule 25, coach and app use one rule; founder decision 2026-12-16):
// who is warned that a streak is at risk. The coach notice ("streak at risk",
// `PatternDetector._streakRisk`) and the 8 pm streak-guardian push
// (`supabase/functions/_shared/streak_risk.ts`) start at the SAME live streak
// of 7 days. Pinned by `supabase/functions/_shared/testdata/
// streak_risk_fixture.json`, read by both sides' tests.

/// The smallest live streak, in days, that is warned.
const int kStreakRiskMinDays = 7;

/// True when a live streak of [streakDays] days is worth a "streak at risk"
/// warning.
bool streakRiskEligible(int streakDays) => streakDays >= kStreakRiskMinDays;
