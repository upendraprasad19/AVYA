// test/contracts/coach_snapshot_custom_food_not_exercise_test.dart
//
// Programme step 4a (docs/plans/custom-food-manage.md, section 0.5 and 2.6): a
// custom FOOD restored from the cloud carries no `type` (the exercise twin of the
// restore stamps `type: 'exercise'`; `_restoreCustomFoods` stamped nothing), and
// `AiSnapshotBuilder._readCustomExercises` walks the WHOLE customBox accepting a
// row whose `type` is null, so the coach was told the food was a custom
// EXERCISE. The reader now selects by the `custom_food_` key prefix alone, as
// `FoodRepository` does.
//
// Mutants (each reddens a test below): the prefix skip removed; the skip applied
// to `custom_exercise_` keys.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  List<String> coachCustomExerciseNames() {
    final ex = AiCoachRepository.instance.buildAiContext()['custom_exercises'];
    return [for (final e in (ex as List)) (e as Map)['name'] as String];
  }

  test('a restored food (no type), a typed food and a created food are never '
      'a custom exercise; real custom exercises still are', () async {
    final box = HiveService.instance.customBox;
    // The whole cloud row, as the restore wrote it before the stamp: NO type.
    await box.put('custom_food_aaaaaaaa-1111-2222-3333-444444444444', {
      'id': 'aaaaaaaa-1111-2222-3333-444444444444',
      'user_id': kTestUserId,
      'name': 'Restored Dal',
      'calories_per_100g': 120,
      'created_at': '2026-11-02T08:00:00+00:00',
    });
    await box.put('custom_food_1700000000000', {
      'id': 'bbbbbbbb-1111-2222-3333-444444444444',
      'name': 'Created Roti',
      'type': 'food',
      'is_custom': true,
    });
    // A food with no id and no type at all.
    await box.put('custom_food_1700000000001', {'name': 'Bare Curd'});
    // Real custom exercises: typed, and untyped (an older shape).
    await box.put('custom_exercise_1', {
      'id': 'e1',
      'name': 'L Sit',
      'type': 'exercise',
      'logging_type': 'timed',
    });
    await box.put('custom_exercise_2', {
      'id': 'e2',
      'name': 'Ring Row',
      'logging_type': 'weight_reps',
    });

    expect(coachCustomExerciseNames()..sort(), ['L Sit', 'Ring Row']);
  });

  test('a food row whose type is food is skipped even under an unexpected key',
      () async {
    await HiveService.instance.customBox.put('odd_key_7', {
      'id': 'f7',
      'name': 'Odd Key Food',
      'type': 'food',
    });
    expect(coachCustomExerciseNames(), isEmpty);
  });
}
