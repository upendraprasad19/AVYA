// The two whole-box walks of the user's `workoutBox` for the Profile screen,
// extracted unchanged so a test can run them over a real stored row
// (AS1c session changes, OI-717, plan
// docs/plans/athlete-state-as1c-session-changes.md T4). Every other reader of
// `workoutBox` filters by a key prefix or a `type`; these two do not, so a
// new row kind in the box must be checked against them.

/// The daily-completion rule (`daily_completion.dart`): a row that says the
/// day [todayStr] (`yyyy-MM-dd`, IST) was completed.
bool isCompletedWorkoutRowFor(Object? raw, String todayStr) {
  if (raw is! Map) return false;
  return raw['date'] == todayStr && raw['status'] == 'completed';
}

/// The data export's `workout_logs` (`user_data_export.dart`): every Map value
/// of the box, copied.
List<Map<String, dynamic>> exportedWorkoutRows(Iterable<Object?> values) => [
      for (final raw in values)
        if (raw is Map) Map<String, dynamic>.from(raw),
    ];
