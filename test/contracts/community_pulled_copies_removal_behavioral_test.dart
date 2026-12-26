// test/contracts/community_pulled_copies_removal_behavioral_test.dart
//
// OI-568 (diagnose ac8d4a, docs/plans/community-pull-own-rows.md section 3.2): the
// one-shot, per-device removal of what the community pull copied into the
// device-wide foodBox and exerciseBox. Account-owned rows only (a food by
// `FoodRepository.isAccountOwnedRow`, an exercise by
// `ExerciseRepository.isAccountOwnedExerciseRow`: `source == 'community'` AND a
// `user_id`), once, surviving sign-out, never throwing, run from every
// `seedIfNeeded` caller including its FAST path. A `source: 'community'` row with
// no `user_id` is shared data and stays in BOTH boxes; a bundled row sharing a
// pulled row's name stays.
//
// Step 3's `_removeOwnFoodCopies` runs first in `seedIfNeeded` with the same food
// predicate, so every test that must prove the NEW function's food leg pre-sets
// step 3's flag; one test runs the other order.
//
// Mutants (each reddens a test below; the diagnose records the run): the exercise
// predicate widened to `source == 'community'` alone (also reddens the four
// library_seed upgrade tests); the `user_id` term dropped from the food predicate
// (also reddens step 3's tests); the food leg skipped; the exercise leg skipped;
// the exercise delete keyed on the name; the flag set before the deletes; the flag
// set despite a throw; step 3's flag reused; the flag in configBox; the call moved
// below the fast path; no flag; (B-pass) the flag set only when something was deleted;
// a silent catch; a dropped await on either delete or on the call; the food leg on the
// exercise predicate; a non-String `user_id` accepted.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';

const _flag = 'community_pulled_copies_removed_v1_done';
const _step3Flag = 'food_box_own_copies_removed_v1_done';

Map<String, dynamic> _bundledFood(String id) =>
    {'id': id, 'name': 'Bundled $id', 'source': 'icanbefitter_seed'};

/// The pull's food row: `user_id` + `source: 'community'`, no `is_custom`.
Map<String, dynamic> _pulledFood(String id) => {
      'id': id,
      'name': 'Pulled $id',
      'user_id': kTestUserId,
      'source': 'community',
      'approved': true,
    };

Map<String, dynamic> _bundledExercise(String id, {String? name}) =>
    {'id': id, 'name': name ?? 'Bundled $id', 'source': 'free-exercise-db'};

/// The pull's exercise row: the whole cloud row, `source` stamped, `user_id` kept.
Map<String, dynamic> _pulledExercise(String id, {String? name}) => {
      'id': id,
      'name': name ?? 'Pulled $id',
      'user_id': kTestUserId,
      'source': 'community',
      'approved_for_library': true,
      'equipment_needed': ['cables'],
    };

/// Shared data from a future service-role feed: `source: 'community'`, NO `user_id`.
Map<String, dynamic> _sharedCommunity(String id) =>
    {'id': id, 'name': 'Global $id', 'source': 'community'};

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  Set<dynamic> foodKeys() => HiveService.instance.foodBox.keys.toSet();
  Set<dynamic> exerciseKeys() => HiveService.instance.exerciseBox.keys.toSet();

  Future<void> seedBoxes() async {
    final hive = HiveService.instance;
    await hive.foodBox.put('F1', _bundledFood('F1'));
    await hive.foodBox.put('P1', _pulledFood('P1'));
    // the old addCustomFood copy: `is_custom`, no `user_id`, no `source`. Only the FOOD
    // predicate takes it, so the food leg cannot borrow the exercise predicate.
    await hive.foodBox
        .put('L1', {'id': 'L1', 'name': 'Own L1', 'is_custom': true, 'type': 'food'});
    await hive.foodBox.put('G1', _sharedCommunity('G1'));
    await hive.exerciseBox.put('E1', _bundledExercise('E1'));
    // a bundled row that SHARES the pulled row's name: the delete never keys on it
    await hive.exerciseBox.put('E2', _bundledExercise('E2', name: 'Same Name'));
    await hive.exerciseBox.put('PX', _pulledExercise('PX', name: 'Same Name'));
    await hive.exerciseBox.put('GX', _sharedCommunity('GX'));
  }

  Future<void> markFastPath() async {
    final hive = HiveService.instance;
    for (final k in const ['seeded', 'seeded_exercises', 'seeded_foods']) {
      await hive.configBox.put(k, true);
    }
    await hive.configBox.put('exercise_library_version', 9999);
    await hive.configBox.put('food_library_version', 9999);
  }

  test('deletes account-owned rows ONLY, in both boxes; shared and bundled rows '
      'stay; the flag survives a sign-out clear of configBox', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true); // so only the NEW function can delete
    await seedBoxes();

    await SeedService.instance.removePulledCommunityCopiesForTests();

    expect(foodKeys(), {'F1', 'G1'},
        reason: 'the pulled food goes, the bundled and the user_id-less row stay');
    expect(exerciseKeys(), {'E1', 'E2', 'GX'},
        reason: 'the pulled exercise goes; the same-name bundled row and the '
            'user_id-less community row stay');
    expect(hive.migrationBox.get(_flag), isTrue);

    await hive.configBox.clear(); // what every sign-out does
    expect(hive.migrationBox.get(_flag), isTrue,
        reason: 'migrationBox survives sign-out; configBox would not');
  });

  test('step 3\'s flag does not suppress this one, and step 3\'s own delete running '
      'first gives the same end state', () async {
    final hive = HiveService.instance;
    await markFastPath();
    await seedBoxes(); // step 3's flag is UNSET here, so its delete runs first
    expect(hive.migrationBox.get(_step3Flag), isNot(true));

    await SeedService.instance.seedIfNeeded();

    expect(foodKeys(), {'F1', 'G1'});
    expect(exerciseKeys(), {'E1', 'E2', 'GX'});
    expect(hive.migrationBox.get(_flag), isTrue);
    expect(hive.migrationBox.get(_step3Flag), isTrue);
  });

  test('runs ONCE: a copy that appears after the flag is left alone', () async {
    final hive = HiveService.instance;
    await hive.exerciseBox.put('PX', _pulledExercise('PX'));
    await SeedService.instance.removePulledCommunityCopiesForTests();
    expect(exerciseKeys(), isEmpty);

    // an old-build tab pulls one more after the flag (plan section 3.3 (i))
    await hive.exerciseBox.put('PY', _pulledExercise('PY'));
    await SeedService.instance.removePulledCommunityCopiesForTests();
    expect(exerciseKeys(), {'PY'}, reason: 'the flag is set: no second scan');
  });

  test('a failing exercise delete leaves the flag UNSET, never escapes, the food '
      'rows already went, and the next launch retries', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true);
    await hive.foodBox.put('P1', _pulledFood('P1'));
    await hive.exerciseBox.put('PX', _pulledExercise('PX'));
    await Hive.box('exerciseBox').close(); // HiveService.exerciseBox now throws
    final reasons = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reasons.add(reason);
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);

    await SeedService.instance.removePulledCommunityCopiesForTests(); // no throw
    expect(reasons, ['seed_service_remove_pulled_community_copies'],
        reason: 'a throw is REPORTED once, with this function\'s own reason');

    expect(hive.migrationBox.get(_flag), isNot(true),
        reason: 'set only after BOTH deletes finished');
    expect(foodKeys(), isEmpty,
        reason: 'the food leg ran first; both deletes sit in one try');

    await Hive.openBox('exerciseBox');
    await SeedService.instance.removePulledCommunityCopiesForTests();
    expect(exerciseKeys(), isEmpty);
    expect(hive.migrationBox.get(_flag), isTrue);
  });

  test('an unopened migrationBox does not throw and counts as not done', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true);
    await hive.exerciseBox.put('PX', _pulledExercise('PX'));
    await Hive.box('migrationBox').close();

    await SeedService.instance.removePulledCommunityCopiesForTests(); // no throw
    expect(exerciseKeys(), {'PX'}, reason: 'nothing deleted without the flag read');

    await Hive.openBox('migrationBox');
    await SeedService.instance.removePulledCommunityCopiesForTests();
    expect(exerciseKeys(), isEmpty);
  });

  test('seedIfNeeded on its FAST path (everything seeded, current versions) '
      'still removes the copies', () async {
    final hive = HiveService.instance;
    await markFastPath();
    await hive.migrationBox.put(_step3Flag, true);
    await seedBoxes();

    await SeedService.instance.seedIfNeeded();

    expect(foodKeys(), {'F1', 'G1'});
    expect(exerciseKeys(), {'E1', 'E2', 'GX'});
    expect(hive.migrationBox.get(_flag), isTrue);
  });

  test('two overlapping seedIfNeeded calls end clean', () async {
    final hive = HiveService.instance;
    await markFastPath();
    await hive.migrationBox.put(_step3Flag, true);
    await seedBoxes();

    await Future.wait([
      SeedService.instance.seedIfNeeded(),
      SeedService.instance.seedIfNeeded(),
    ]);

    expect(foodKeys(), {'F1', 'G1'});
    expect(exerciseKeys(), {'E1', 'E2', 'GX'});
  });

  test('isAccountOwnedExerciseRow: the shape table', () {
    bool owned(Map<String, dynamic> row) =>
        ExerciseRepository.isAccountOwnedExerciseRow(row);
    expect(owned({'source': 'community', 'user_id': 'u1'}), isTrue);
    expect(owned({'source': 'community', 'user_id': 7}), isTrue,
        reason: 'any present user_id marks an account row, not only a String');
    expect(owned({'source': 'community', 'user_id': ''}), isTrue,
        reason: 'a present user_id, even empty, marks an account row (as foods)');
    expect(owned({'source': 'community'}), isFalse, reason: 'shared data');
    expect(owned({'source': 'community', 'user_id': null}), isFalse);
    expect(owned({'source': 'free-exercise-db', 'user_id': 'u1'}), isFalse,
        reason: 'only the pull stamps source community; a user_id alone is not it');
    expect(owned({'user_id': 'u1'}), isFalse);
    expect(owned({'source': 'Community', 'user_id': 'u1'}), isFalse,
        reason: 'exact spelling: the pull writes the lower-case literal');
    expect(owned(<String, dynamic>{}), isFalse);
  });

  test('NOTHING TO DELETE (the common state: the live project has no approved row): '
      'the flag is still set, and no row is touched', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true);
    await hive.foodBox.put('F1', _bundledFood('F1'));
    await hive.foodBox.put('G1', _sharedCommunity('G1'));
    await hive.exerciseBox.put('E1', _bundledExercise('E1'));
    await hive.exerciseBox.put('GX', _sharedCommunity('GX'));

    await SeedService.instance.removePulledCommunityCopiesForTests();

    expect(hive.migrationBox.get(_flag), isTrue,
        reason: 'set whether or not anything was deleted, or every launch rescans');
    expect(foodKeys(), {'F1', 'G1'});
    expect(exerciseKeys(), {'E1', 'GX'});
  });

  test('the SLOW path of the real seedIfNeeded (a version-bump re-seed) also removes '
      'the pulled copies and keeps the shared row', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true);
    for (final k in const ['seeded', 'seeded_exercises', 'seeded_foods']) {
      await hive.configBox.put(k, true);
    }
    await hive.configBox.put('exercise_library_version', 1); // stale: re-seeds
    await hive.configBox.put('food_library_version', 9999);
    await hive.exerciseBox.put('PX', _pulledExercise('PX'));
    await hive.exerciseBox.put('GX', _sharedCommunity('GX'));

    await SeedService.instance.seedIfNeeded();

    expect(hive.exerciseBox.containsKey('PX'), isFalse);
    expect(hive.exerciseBox.containsKey('GX'), isTrue);
    expect(hive.exerciseBox.length, greaterThan(800),
        reason: 'the bundled library was really re-seeded on this path');
    expect(hive.migrationBox.get(_flag), isTrue);
  });

  test('SOURCE PIN (the awaits and the order are unobservable at runtime: Hive applies '
      'deleteAll in memory before its first await, and the flag lives in another '
      'box): the function awaits food delete, then exercise delete, then the flag, and '
      'seedIfNeeded awaits the call right after step 3\'s', () {
    final src = File('lib/core/services/seed_service.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
        .replaceAll(RegExp(r'//.*'), '');
    final fn = src.substring(src.indexOf('Future<void> _removePulledCommunityCopies() async'));
    final food = fn.indexOf('await foodBox.deleteAll(foodKeys)');
    final exercise = fn.indexOf('await exerciseBox.deleteAll(exerciseKeys)');
    final flag = fn.indexOf('await migration.put(_pulledCopiesFlag, true)');
    expect(food, greaterThan(-1));
    expect(exercise, greaterThan(food));
    expect(flag, greaterThan(exercise));
    final own = src.indexOf('await _removeOwnFoodCopies();');
    final pulled = src.indexOf('await _removePulledCommunityCopies();');
    expect(own, greaterThan(-1));
    expect(pulled, greaterThan(own));
    expect(src.indexOf('await _removePulledCommunityCopies();'),
        lessThan(src.indexOf('final configBox = _hive.configBox;')),
        reason: 'before the fast path, so every caller runs it');
  });

  test('GUARD: the bundled assets hold no row either predicate would delete (the '
      'delete\'s premise; a seed regenerated from the cloud tables must not break '
      'it)', () {
    for (final path in const [
      'assets/data/exercise_library.json',
      'assets/data/food_database.json',
    ]) {
      final rows =
          (jsonDecode(File(path).readAsStringSync()) as List).cast<Map<String, dynamic>>();
      expect(rows, isNotEmpty, reason: path);
      expect(rows.where(ExerciseRepository.isAccountOwnedExerciseRow), isEmpty,
          reason: path);
      expect(rows.where(FoodRepository.isAccountOwnedRow), isEmpty, reason: path);
      expect(rows.where((r) => r['source'] == 'community'), isEmpty, reason: path);
      expect(rows.where((r) => r.containsKey('user_id')), isEmpty, reason: path);
    }
  });

  // OI-610 (diagnose b5f610): the server's plateau scan reads the cloud library alone for
  // "is this lift compound", because after this delete no other row of a bundled name is
  // left for `getByExactName` to read first. The pulled key is a UUID starting with a digit:
  // it sorts BEFORE the bundled id, the order in which the old lookup read the wrong row.
  test('a pulled community row of a bundled compound name is read first before the '
      'delete, and the bundled row decides after it (OI-610)', () async {
    final hive = HiveService.instance;
    await hive.migrationBox.put(_step3Flag, true);
    const bundledId = 'Z908';
    const pulledId = '0a1b2c3d-0000-4000-8000-000000000001';
    await hive.exerciseBox.put(bundledId, {
      ..._bundledExercise(bundledId, name: 'Shadow Press Z'),
      'exercise_type': ['compound'],
    });
    await hive.exerciseBox.put(pulledId, _pulledExercise(pulledId, name: 'Shadow Press Z'));
    final repo = ExerciseRepository.instance;
    expect(repo.getByExactName('Shadow Press Z')!['id'], pulledId,
        reason: 'the fixture must put the community row first in key order');
    expect(repo.isCompoundByExactName('Shadow Press Z'), isFalse);

    await SeedService.instance.removePulledCommunityCopiesForTests();

    expect(repo.getByExactName('Shadow Press Z')!['id'], bundledId);
    expect(repo.isCompoundByExactName('Shadow Press Z'), isTrue);
  });
}
