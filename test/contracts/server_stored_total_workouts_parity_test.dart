// OI-605 (rule 25, coach and app use one rule) — the workout count the rank rule states is the STORED
// `total_workouts_done`, read the way `RankService.totalWorkoutsDone()` reads it. The server's promotion job
// (`evaluate-rank-promotions`) and `getPromotionStatus` read the cloud copy through the port `storedTotalWorkouts`
// (`supabase/functions/_shared/rank_engine.ts`), checked against the same fixture by
// `supabase/functions/_shared/stored_total_workouts_test.ts`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';

import '../helpers/hive_test_setup.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/stored_total_workouts_fixture.json';

void main() {
  late Directory tempDir;
  setUpAll(() async {
    tempDir = await setUpHiveForTests();
  });
  tearDownAll(() async {
    await tearDownHiveForTests(tempDir);
  });

  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture has cases', () => expect(cases.length, greaterThan(6)));

  for (final c in cases) {
    test('RankService.totalWorkoutsDone: ${c['name']}', () async {
      await HiveService.instance.userBox.put('progress', {
        'last_workout_date': '2026-12-01',
        if (c['absent'] != true) 'total_workouts_done': c['stored'],
      });
      expect(RankService.instance.totalWorkoutsDone(), c['expected']);
    });
  }
}
