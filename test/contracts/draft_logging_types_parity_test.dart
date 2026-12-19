// OI-604 / OI-694: the logging types the coach's tag draft saves, and the
// distance it saves with them. The server's prompt
// sentence is tested against the same fixture
// (supabase/functions/_shared/water_sizes_test.ts), so the model is told
// exactly the types this draft writes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';

void main() {
  final fixture = jsonDecode(File(
          'supabase/functions/_shared/testdata/draft_logging_types_fixture.json')
      .readAsStringSync()) as Map<String, dynamic>;

  test('kDraftLoggingTypes is the fixture\'s list', () {
    expect(kDraftLoggingTypes, (fixture['types'] as List).toSet());
    expect(kDraftLoggingTypes.length, (fixture['types'] as List).length);
    for (final t in fixture['not_named'] as List) {
      expect(kDraftLoggingTypes.contains(t), isFalse);
    }
  });

  test('OI-694: the draft saves the distance its card shows: a cardio draft '
      'carries minutes and km, and a set that carries passes its own', () {
    final run = DraftExercise(
        name: 'Run',
        loggingType: 'cardio',
        sets: [],
        durationMins: 30,
        distanceKm: 5);
    final sets = draftExerciseSets(run);
    expect(sets.length, 1);
    expect(sets.single.durationSec, 1800);
    expect(sets.single.distanceKm, 5.0);
    expect(sets.single.weightKg, 0);
    expect(sets.single.reps, 0);
    for (final t in ['weight_reps', 'bodyweight_reps', 'timed']) {
      final e = DraftExercise(
          name: 'X',
          loggingType: t,
          sets: [DraftSet(weightKg: 40, reps: 8, durationSecs: 30, distanceKm: 2)]);
      final s = draftExerciseSets(e).single;
      expect([s.weightKg, s.reps, s.durationSec, s.distanceKm], [40, 8, 30, 2.0],
          reason: t);
    }
  });
}
