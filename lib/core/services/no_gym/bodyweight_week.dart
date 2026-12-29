import 'dart:convert';

import '../../../shared/repositories/plan_engine/training_history_analyzer.dart';
import '../../../shared/repositories/plan_generator.dart';
import '../../utils/injury_vocab.dart';
import '../hive_service.dart';
import 'no_gym_rules.dart';

/// The user's training week with nothing but the body (first month 3c): the plan
/// generator's own, phase 1, as the coach's hotel workout: a stand-in, no
/// progression. Kept while the profile fields it is made of stand.
class BodyweightWeek {
  BodyweightWeek._();
  static final BodyweightWeek instance = BodyweightWeek._();

  String? _madeOf;
  List<Map<String, dynamic>> _made = const [];

  /// The content of each training day, in the order of the week.
  List<Map<String, dynamic>> days() {
    final raw = HiveService.instance.userBox.get('profile');
    final profile = raw is Map ? raw : const <String, dynamic>{};
    final perWeek = profile['days_per_week'];
    final (goal, level, days, injuries) = (
      profile['primary_goal'] as String? ?? 'general_fitness',
      profile['fitness_experience'] as String? ?? 'beginner',
      perWeek is num ? perWeek.toInt().clamp(1, 7) : 4,
      InjuryVocab.fromProfile(profile['injuries']),
    );
    // The generator reads the session length from the profile itself.
    final madeOf = jsonEncode([
      goal, level, days, injuries, //
      '${TrainingHistoryAnalyzer.sessionMinutesFromProfile()}',
    ]);
    if (madeOf == _madeOf) return _made;
    final phase = PlanGenerator.instance.generate(
      goal: goal,
      equipment: 'bodyweight',
      daysPerWeek: days,
      experienceLevel: level,
      injuries: injuries,
    );
    _made = [
      for (final day in phase.workouts)
        if (bareContent(workoutContentOf(day)) case final content
            when (content['exercises'] as List).isNotEmpty)
          content,
    ];
    _madeOf = madeOf;
    return _made;
  }
}
