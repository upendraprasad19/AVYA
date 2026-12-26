import 'package:icanbefitter/core/services/hive_service.dart';

/// OI-730: the reps the plan asked for in the session of [log] (an `exlog_*`
/// row): `reps` of this lift in that day's `schedule_<date>` row. Null when that
/// is not one whole number for exactly this lift: no row, the lift not in it
/// (added or swapped in during the workout), in it twice, put there by a coach
/// swap (`swapped_via`: it can carry the reps of the lift it replaced), or a text
/// like "8-12". Never throws.
int? askedRepsOf(Map log) {
  try {
    final date = log['date'];
    if (date is! String || date.length < 10) return null;
    // Older rows can hold a full timestamp.
    final row = HiveService.instance.workoutBox
        .get('schedule_${date.substring(0, 10)}');
    final exercises = row is Map ? row['exercises'] : null;
    if (exercises is! List) return null;

    bool same(Map e, String key) {
      final v = log[key];
      return v is String && v.isNotEmpty && e[key] == v;
    }

    final hits = [
      for (final e in exercises)
        if (e is Map && (same(e, 'exercise_name') || same(e, 'exercise_id'))) e,
    ];
    if (hits.length != 1 || hits.single['swapped_via'] != null) return null;
    final reps = hits.single['reps'];
    final asked = reps is int
        ? reps
        : reps is String
            ? int.tryParse(reps)
            : null;
    return asked != null && asked > 0 ? asked : null;
  } catch (_) {
    return null;
  }
}
