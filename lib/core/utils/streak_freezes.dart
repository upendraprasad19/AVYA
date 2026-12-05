// OI-538 Landing 3b (N2): the ONE rule for how many streak freezes the app
// shows, and against which cap. Home's badge (`StreakFreezeNotifier`,
// `streakFreezeMaxProvider`), the Profile service record and the coach
// snapshot all call these two functions; none keeps its own copy.

/// The most freezes the user can hold: 3 for PRO, 1 for free.
int streakFreezeCap({required bool isPro}) => isPro ? 3 : 1;

/// The freezes the app shows: the stored stock, 1 when nothing is stored
/// yet (a fresh install starts with one), clamped to `[0, cap]` so a
/// restored or legacy value above the cap (an 8, or a lapsed PRO's 3) never
/// shows as more than the user can hold (bug f8c1a5).
int shownStreakFreezes(Map<dynamic, dynamic>? progress,
    {required bool isPro}) {
  final raw = progress?['streak_freezes_available'];
  // A non-number (never written by the app) reads as nothing stored.
  final stored = raw is num ? raw.toInt() : 1;
  return stored.clamp(0, streakFreezeCap(isPro: isPro));
}
