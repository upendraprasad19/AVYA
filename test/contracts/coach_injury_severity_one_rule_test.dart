// OI-600 (coach and app one rule): the app's injury swap planner takes
// `severity` and does not read it, so the coach's severity text must say the
// swaps are the same for mild, moderate and severe. (a) holds the app side,
// (b) holds the text side: change one without the other and this file reds.
// Limit: (a) runs `InjurySwapPlanner.plan` for every body part the tool
// offers; a severity rule added OUTSIDE `plan` (the preview or the dispatcher)
// is not seen here.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/injury_swap_planner.dart';

import '../helpers/hive_test_setup.dart';

const _toolFile =
    'supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts';

// The 13 parts of the tool's `bodyPart` enum.
const _bodyParts = [
  'shoulder', 'elbow', 'wrist', 'lower_back', 'upper_back', 'knee', 'ankle',
  'hip', 'neck', 'chest', 'hamstring', 'quad', 'calf',
];

const _severityText = 'How bad the user says it is. It does NOT change the '
    'swaps: mild, moderate and severe get the same swap list, so never say '
    'otherwise. When severe, also tell the user to rest that area and see a '
    'doctor before training it.';

Map<String, dynamic> _row(
  String name,
  String category,
  String primary, [
  String? secondary,
]) =>
    {
      'id': name,
      'name': name,
      'exercise_id': name,
      'exercise_name': name,
      'category': category,
      'primary_muscles': [primary],
      if (secondary != null) 'secondary_muscles': [secondary],
    };

void main() {
  late Directory dir;

  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(dir));

  test('InjurySwapPlanner.plan gives one swap list for all three severities',
      () async {
    // A primary hit, a secondary-only hit, two safe substitutes for their
    // category, and a hit whose category has no substitute.
    final planned = [
      _row('Triceps Pushdown', 'push', 'triceps'),
      _row('Bench Press', 'push', 'chest', 'triceps'),
      _row('Barbell Row', 'pull', 'back', 'biceps'),
      _row('Squat', 'legs', 'quads', 'glutes'),
    ];
    final library = [
      ...planned,
      _row('Chest Fly', 'push', 'chest'),
      _row('Pec Deck', 'push', 'chest'),
    ];
    for (final ex in library) {
      await HiveService.instance.exerciseBox.put(ex['id'], ex);
    }
    for (var i = 0; i < 2; i++) {
      final day = istDateStr(DateTime.now().add(Duration(days: i)));
      await HiveService.instance.workoutBox.put('schedule_$day', {
        'date': day,
        'type': 'workout',
        'status': 'planned',
        'exercises': planned,
      });
    }

    Future<(List<String>, List<String>)> planFor(
        String bodyPart, String severity) async {
      final plan = await InjurySwapPlanner.instance
          .plan(bodyPart: bodyPart, severity: severity, daysAhead: 2);
      return (
        [
          for (final s in plan.swaps)
            '${s.date}|${s.fromId}|${s.fromName}|${s.toId}|${s.toName}'
        ],
        [for (final u in plan.unplaced) '${u.date}|${u.exerciseName}'],
      );
    }

    final elbow = await planFor('elbow', 'mild');
    expect(elbow.$1, hasLength(4), reason: 'two swaps on each of two days');
    expect(elbow.$2, hasLength(2), reason: 'the row has no substitute');
    final knee = await planFor('knee', 'mild');
    expect(knee.$2, hasLength(2), reason: 'the squat is hit on both days');
    for (final part in _bodyParts) {
      final mild = await planFor(part, 'mild');
      for (final severity in ['moderate', 'severe']) {
        final other = await planFor(part, severity);
        expect(other.$1, mild.$1, reason: '$part $severity');
        expect(other.$2, mild.$2, reason: '$part $severity');
      }
    }
  });

  test('the coach is told severity does not change the swaps', () {
    final code = File(_toolFile)
        .readAsLinesSync()
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(code, contains('"$_severityText"'));
  });
}
