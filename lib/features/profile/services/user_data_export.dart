// What the data export of the Profile screen holds (`export_data.dart` writes
// the file and shares it). Its own function so that a test can run it over real
// boxes (OI-744 review).

import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';

import 'workout_box_walks.dart';

/// The user's data as one JSON-ready map. Each count is of the rows exported,
/// not of the box: a box also holds bookkeeping keys (OI-493, OI-744).
Map<String, dynamic> userDataExport({
  required DateTime at,
  required Box userBox,
  required Box workoutBox,
  required Box nutritionBox,
  required Box healthBox,
}) {
  // Every Map value, the stored session changes included (OI-717).
  final workouts = exportedWorkoutRows(workoutBox.values);

  // OI-348 Landing 1a-ii (§5): only meal rows (`nlog_` keys); the box also
  // holds sync bookkeeping maps (the skip indexes, the slot ledger, cursor and
  // meta), which are not user data.
  final nutrition = <Map<String, dynamic>>[];
  for (final key in nutritionBox.keys) {
    if (key is! String || !key.startsWith('nlog_')) continue;
    final raw = nutritionBox.get(key);
    if (raw is Map) nutrition.add(Map<String, dynamic>.from(raw));
  }

  final health = <Map<String, dynamic>>[
    for (final raw in healthBox.values)
      if (raw is Map) Map<String, dynamic>.from(raw),
  ];

  // What the user told Home, each one JSON string of the workout box.
  final told = <String, dynamic>{};
  for (final key in const [
    MissedQuestionStore.key,
    SickDaysStore.key,
    WeeklyAimStore.key,
    FirstWeekStore.key,
  ]) {
    final raw = workoutBox.get(key);
    if (raw is! String) continue;
    try {
      told[key] = jsonDecode(raw);
    } on FormatException {
      // Not readable: the app takes it as nothing said, too.
    }
  }

  return {
    'exported_at': at.toIso8601String(),
    'profile': Map<String, dynamic>.from(userBox.get('profile') as Map? ?? {}),
    'workout_logs': workouts,
    'workout_logs_count': workouts.length,
    'nutrition_logs': nutrition,
    'nutrition_logs_count': nutrition.length,
    'health_logs': health,
    'health_logs_count': health.length,
    ...told,
  };
}
