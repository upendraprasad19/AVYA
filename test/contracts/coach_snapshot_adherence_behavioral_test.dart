// OI-613 (rule 25, coach and app use one rule) — BEHAVIORAL: the coach snapshot carries the app's OWN adherence
// (`WorkoutRepository.getWorkoutAdherence`, the completion rule) for the last 28 days on every turn, as
// `workout_adherence_4w`, so the coach never infers adherence from `cadence` (workouts LOGGED per week). The key is
// never trimmed, and `cadence.plan_target` is the stored days per week or null (it was an invented 4).
//
// Server side: `supabase/functions/_shared/captain_manual_adherence_test.ts` (the manual reads this key).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;
  setUpAll(() async {
    tempDir = await setUpHiveForTests();
  });
  tearDownAll(() async {
    await tearDownHiveForTests(tempDir);
  });

  String dayBack(int n) =>
      istDateStr(DateTime.now().toUtc().subtract(Duration(days: n)));

  Future<void> seed() async {
    final hive = HiveService.instance;
    await hive.workoutBox.clear();
    await hive.userBox.put('profile', {
      'name': 'T',
      'days_per_week': 3,
      'onboarding_completed_at': DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 100))
          .toIso8601String(),
    });
    Future<void> put(int back, String status) => hive.workoutBox.put(
        'schedule_${dayBack(back)}',
        {'date': dayBack(back), 'type': 'workout', 'status': status});
    // inside the 28 days: 6 planned training days, 4 completed
    for (final b in [2, 4, 9, 20]) {
      await put(b, 'completed');
    }
    for (final b in [6, 13]) {
      await put(b, 'planned');
    }
    // outside the 28 days, inside 90: these must NOT be in the 4-week figure
    for (final b in [40, 45, 50]) {
      await put(b, 'planned');
    }
  }

  test('workout_adherence_4w is getWorkoutAdherence over 28 days, on every build', () async {
    await seed();
    final want = WorkoutRepository.instance.getWorkoutAdherence(days: 28);
    expect(want, {'planned': 6, 'completed': 4, 'missed': 2, 'rate_percent': 66});
    // the windows differ on this data, so a wrong window cannot pass
    expect(WorkoutRepository.instance.getWorkoutAdherence(days: 90), isNot(want));
    expect(WorkoutRepository.instance.getWorkoutAdherence(days: 7), isNot(want));

    final ctx = AiCoachRepository.instance.buildAiContext();
    expect(ctx['workout_adherence_4w'], want);
    expect(AiSnapshotBuilder.kSnapshotAdherenceDays, 28);
  });

  test('nothing planned: the counts are sent with NO rate (never 0 percent)', () async {
    await HiveService.instance.workoutBox.clear();
    final ctx = AiCoachRepository.instance.buildAiContext();
    final a = ctx['workout_adherence_4w'] as Map;
    expect(a['planned'], 0);
    expect(a.containsKey('rate_percent'), isFalse);
  });

  test('a read that throws omits the KEY (never an empty map, never a 0 rate)', () async {
    await seed();
    AiSnapshotBuilder.debugWorkoutAdherence4w = () => throw StateError('boom');
    addTearDown(() => AiSnapshotBuilder.debugWorkoutAdherence4w = null);
    final ctx = AiCoachRepository.instance.buildAiContext();
    expect(ctx.containsKey('workout_adherence_4w'), isFalse);
    // the rest of the snapshot is still built
    expect(ctx.containsKey('cadence'), isTrue);
  });

  test('the key is in the never-trimmed set (a halved map would lose rate_percent)', () {
    expect(AiSnapshotBuilder.trimKeepKeys, contains('workout_adherence_4w'));
  });

  test('cadence.plan_target is the stored days per week, null when none is stored', () async {
    await seed();
    var ctx = AiCoachRepository.instance.buildAiContext();
    expect((ctx['cadence'] as Map)['plan_target'], 3);
    await HiveService.instance.userBox.put('profile', {'name': 'T'});
    ctx = AiCoachRepository.instance.buildAiContext();
    expect((ctx['cadence'] as Map)['plan_target'], isNull);
  });
}
