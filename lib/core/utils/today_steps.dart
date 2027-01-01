// OI-538 Landing 3b (N8): the ONE rule for "today's steps". Home's step card
// (`TodayStepsNotifier`) and the coach snapshot (`today_steps`) both call it.

/// The steps of the `step_log` row dated [todayStr] (an IST day key), else 0.
///
/// The legacy `steps_today` / `steps_date` keys are NOT read: the health sync
/// writes them in the same write as the `step_log` row, so they never hold a
/// different number for today.
int todayStepsOf(Iterable<dynamic> healthValues, String todayStr) =>
    todayStepLogOf(healthValues, todayStr) ?? 0;

/// Whether [steps] of today says something: while the step sync of this phone is
/// off, 0 is "nobody counted" and not a day without a step (OI-776). Home's row
/// then says CONNECT and the coach gets null.
bool stepsAreKnown({required int steps, required bool syncOn}) =>
    steps > 0 || syncOn;

/// The same row as [todayStepsOf], or null when there is no `step_log` row
/// for [todayStr] with a number of steps (the Profile tile's "no data").
int? todayStepLogOf(Iterable<dynamic> healthValues, String todayStr) {
  for (final raw in healthValues) {
    if (raw is! Map) continue;
    if (raw['type'] == 'step_log' && raw['date'] == todayStr) {
      final steps = raw['steps'];
      return steps is num ? steps.toInt() : null;
    }
  }
  return null;
}
