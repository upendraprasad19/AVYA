// No gym for a while (first month 3c, plan docs/plans/2026-12-29-first-month-3c-no-gym.md).
// Pure: IST dates as `YYYY-MM-DD`, schedule rows as plain maps.

import '../../../shared/repositories/plan_engine/equipment_capability.dart';
import '../../../shared/repositories/plan_engine/models.dart';
import '../../utils/equipment_vocab.dart';
import '../day_swap/day_swap_rules.dart';

/// On a row whose workout was made a bodyweight one: the gym workout it stands
/// for. Content, so it moves with the workout in a day swap.
const String kGymDayKey = 'gym_day';

/// The days without a gym, both ends included.
class NoGym {
  const NoGym({required this.from, required this.until, required this.asks});

  final String from;
  final String until;

  /// Home asks "Still no gym?" on the last day (not for a single day).
  final bool asks;

  static NoGym? parse(Object? raw) {
    if (raw is! Map) return null;
    final (from, until) = (raw['from'], raw['until']);
    if (from is! String || until is! String) return null;
    if (DateTime.tryParse(from) == null || DateTime.tryParse(until) == null) {
      return null;
    }
    return NoGym(from: from, until: until, asks: raw['ask'] == true);
  }

  Map<String, dynamic> toMap() => {
    'from': from,
    'until': until,
    if (asks) 'ask': true,
  };

  bool covers(String date) =>
      date.compareTo(from) >= 0 && date.compareTo(until) <= 0;
}

/// What a body and a room can do: no bar at home counts, the user is away.
final Set<String> _bare = EquipmentVocab.effectiveItems(
  'bodyweight',
  null,
  null,
);

bool _canDoAnywhere(Object? exercise) =>
    exercise is Map &&
    EquipmentCapability.canPerform(exercise['equipment_needed'], _bare);

/// A planned workout of the plan that needs equipment. The user's own template
/// stays what they made it, and so does a workout the coach made for a hotel.
bool goesBodyweight(Map<String, dynamic> row) {
  final exercises = row['exercises'];
  return row['type'] == 'workout' &&
      row['status'] == 'planned' &&
      row['reason'] != 'sick' &&
      row['template_id'] == null &&
      row['generated_via'] != 'ai_coach_hotel' &&
      row[kGymDayKey] == null &&
      exercises is List &&
      exercises.isNotEmpty &&
      !exercises.every(_canDoAnywhere);
}

/// [day] of the generator as a row holds it.
Map<String, dynamic> workoutContentOf(WorkoutDay day) => {
  'workout_name': day.name,
  'workout_focus': day.focus,
  'exercises': [for (final e in day.exercises) e.toMap()],
  if (day.warmup.isNotEmpty) 'warmup': [for (final e in day.warmup) e.toMap()],
  if (day.cooldown.isNotEmpty)
    'cooldown': [for (final e in day.cooldown) e.toMap()],
  if (day.finisher.isNotEmpty)
    'finisher': [for (final e in day.finisher) e.toMap()],
};

/// [content] without what cannot be done anywhere.
Map<String, dynamic> bareContent(Map<String, dynamic> content) => {
  for (final e in content.entries)
    e.key: e.value is List
        ? (e.value as List).where(_canDoAnywhere).toList()
        : e.value,
};

/// What belongs to the date and to its place in the week, not to the workout.
Map<String, dynamic> _placeOf(Map<String, dynamic> row) {
  final content = DaySwapRules.contentOf(row);
  return {
    for (final e in row.entries)
      if (!content.containsKey(e.key)) e.key: e.value,
  };
}

/// [row] with the bodyweight workout [content], its own kept inside.
Map<String, dynamic> bodyweightRow(
  Map<String, dynamic> row,
  Map<String, dynamic> content,
) {
  final own = DaySwapRules.contentOf(row);
  return {
    ..._placeOf(row),
    'type': 'workout',
    'status': row['status'],
    'completed_at': row['completed_at'],
    'workout_day_index': ?row['workout_day_index'],
    ...content,
    kGymDayKey: own,
  };
}

/// The gym workout of [row] back in its place, null when it holds none. How the
/// day went (done, when, for how long) stays.
Map<String, dynamic>? gymRow(Map<String, dynamic> row) {
  final own = row[kGymDayKey];
  if (own is! Map) return null;
  return {
    ..._placeOf(row),
    ...Map<String, dynamic>.from(own),
    for (final key in const ['status', 'completed_at', 'duration_seconds'])
      key: ?row[key],
  };
}
