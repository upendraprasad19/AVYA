// test/contracts/food_box_own_copies_removal_behavioral_test.dart
//
// OI-557 (diagnose a59977, docs/plans/foodsearch-own-foods.md section 2.4): the
// one-shot, per-device removal of account-owned rows from the device-wide foodBox
// that the old `addCustomFood` (and the community pull) wrote. The read filter
// already hides them; this is hygiene, so it must be exactly that: delete the
// account-owned rows ONLY, once, survive sign-out, never throw, and run from every
// `seedIfNeeded` caller including its FAST path.
//
// Mutants (each reddens a test below): M9 delete every `source`-tagged row; M10
// the flag set before the delete; M11 the flag in configBox (sign-out clears it);
// M18 the call moved below the fast-path return; M19 no flag (runs every call);
// the predicate dropping a term (also M13 / M14 of the sibling file).
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';

import '../helpers/hive_test_setup.dart';

const _flag = 'food_box_own_copies_removed_v1_done';

/// A bundled row: `source`, no `user_id`, no `is_custom`.
Map<String, dynamic> _bundled(String id) =>
    {'id': id, 'name': 'Bundled $id', 'source': 'icanbefitter_seed'};

/// The old `addCustomFood` copy: `is_custom`, no `user_id`.
Map<String, dynamic> _legacy(String id) =>
    {'id': id, 'name': 'Own $id', 'is_custom': true, 'type': 'food'};

/// The community pull's row: `user_id` + `source: 'community'`, no `is_custom`.
Map<String, dynamic> _pulled(String id) => {
      'id': id,
      'name': 'Pulled $id',
      'user_id': kTestUserId,
      'source': 'community',
      'approved': true,
    };

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  Set<dynamic> foodKeys() => HiveService.instance.foodBox.keys.toSet();

  test('deletes account-owned rows ONLY, sets the flag, and the flag survives a '
      'sign-out clear of configBox (M9, M11)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('F1', _bundled('F1'));
    await hive.foodBox.put('L1', _legacy('L1'));
    await hive.foodBox.put('P1', _pulled('P1'));
    // a library row from a service-role feed: source community, NO user_id, NO
    // is_custom. It is shared data and must survive (a delete widened to
    // `source == 'community'` would take it).
    await hive.foodBox.put('G1',
        {'id': 'G1', 'name': 'Global G1', 'source': 'community'});

    await SeedService.instance.removeOwnFoodCopiesForTests();

    expect(foodKeys(), {'F1', 'G1'},
        reason: 'the shared rows stay, both account-owned copies go');
    expect(hive.migrationBox.get(_flag), isTrue);

    await hive.configBox.clear(); // what every sign-out does
    expect(hive.migrationBox.get(_flag), isTrue,
        reason: 'migrationBox survives sign-out; configBox would not');
  });

  test('runs ONCE: a copy that appears after the flag is left alone, and the '
      'second call does nothing (M19)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('L1', _legacy('L1'));
    await SeedService.instance.removeOwnFoodCopiesForTests();
    expect(foodKeys(), isEmpty);

    // an old-build tab writes one more after the flag: the read filter hides it
    await hive.foodBox.put('L2', _legacy('L2'));
    await SeedService.instance.removeOwnFoodCopiesForTests();
    expect(foodKeys(), {'L2'}, reason: 'the flag is set: no second scan');
  });

  test('a delete that fails leaves the flag UNSET, never escapes, and the next '
      'launch retries (M10)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('L1', _legacy('L1'));
    await Hive.box('foodBox').close(); // HiveService.foodBox now throws

    await SeedService.instance.removeOwnFoodCopiesForTests(); // must not throw
    expect(hive.migrationBox.get(_flag), isNot(true),
        reason: 'set only after the delete finished');

    await Hive.openBox('foodBox');
    await SeedService.instance.removeOwnFoodCopiesForTests();
    expect(foodKeys(), isEmpty);
    expect(hive.migrationBox.get(_flag), isTrue);
  });

  test('an unopened migrationBox does not throw and counts as not done', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('L1', _legacy('L1'));
    await Hive.box('migrationBox').close();

    await SeedService.instance.removeOwnFoodCopiesForTests(); // must not throw
    expect(foodKeys(), {'L1'}, reason: 'nothing deleted without the flag read');

    await Hive.openBox('migrationBox');
    await SeedService.instance.removeOwnFoodCopiesForTests();
    expect(foodKeys(), isEmpty);
  });

  test('seedIfNeeded on its FAST path (everything seeded, current versions) '
      'still removes a copy (M18)', () async {
    final hive = HiveService.instance;
    for (final k in const ['seeded', 'seeded_exercises', 'seeded_foods']) {
      await hive.configBox.put(k, true);
    }
    await hive.configBox.put('exercise_library_version', 9999);
    await hive.configBox.put('food_library_version', 9999);
    await hive.foodBox.put('F1', _bundled('F1'));
    await hive.foodBox.put('L1', _legacy('L1'));

    await SeedService.instance.seedIfNeeded();

    expect(foodKeys(), {'F1'});
    expect(hive.migrationBox.get(_flag), isTrue);
  });

  test('two overlapping seedIfNeeded calls end clean', () async {
    final hive = HiveService.instance;
    for (final k in const ['seeded', 'seeded_exercises', 'seeded_foods']) {
      await hive.configBox.put(k, true);
    }
    await hive.configBox.put('exercise_library_version', 9999);
    await hive.configBox.put('food_library_version', 9999);
    await hive.foodBox.put('F1', _bundled('F1'));
    await hive.foodBox.put('L1', _legacy('L1'));
    await hive.foodBox.put('P1', _pulled('P1'));

    await Future.wait([
      SeedService.instance.seedIfNeeded(),
      SeedService.instance.seedIfNeeded(),
    ]);

    expect(foodKeys(), {'F1'});
    expect(hive.migrationBox.get(_flag), isTrue);
  });
}
