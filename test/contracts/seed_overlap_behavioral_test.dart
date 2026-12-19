// OI-542 (diagnose in docs/diagnoses/): after the fix the splash's late `seedIfNeeded` can overlap a seed another
// caller started (five other callers seed for themselves). Two overlapping seeds duplicate work and lose nothing:
// `putAll` is keyed and idempotent, and the prune deletes only the retired ids (`merged_ids` minus the shipped
// ids), so no interleaving removes a row a `putAll` writes, revives a retired id, or touches a community row.
// Drives the REAL SeedService twice at once on an upgrade-needed box.
//
// Mutations (each reddens a test below): delete the `pruneRetired(... retiredLibraryIds(...))` line in
// `_seedExercises` (the retired id survives); delete the `putAll` there (the shipped ids are missing).
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs (CLAUDE.md section 4.9).
//
// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/seed_service.dart';

import '../helpers/hive_test_setup.dart';

List<Map<String, dynamic>> _bundled() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>();

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  test('two overlapping seeds on an upgrade-needed box end in ONE state', () async {
    final hive = HiveService.instance;
    final bundled = _bundled();
    final shipped = {for (final r in bundled) r['id'] as String};
    final retired = SeedService.retiredLibraryIds(bundled);
    expect(retired, isNotEmpty, reason: 'precondition: the bundle retires ids');
    const community = '0c5e9f2a-1111-4b2c-9d3e-123456789abc';

    // An install at an older library version that still holds a retired row,
    // one stale shipped row, and a community row.
    for (final id in retired) {
      await hive.exerciseBox.put(id, {'id': id, 'name': 'retired $id'});
    }
    await hive.exerciseBox.put('E046', {'id': 'E046', 'name': 'stale'});
    await hive.exerciseBox.put(community, {'id': community, 'name': 'Community Row'});
    await hive.configBox.put('seeded', true);
    await hive.configBox.put('seeded_exercises', true);
    await hive.configBox.put('seeded_foods', true);
    await hive.configBox.put('exercise_library_version', 1);
    await hive.configBox.put('food_library_version', 9999);

    // Two seeds at once (the splash's late one and another caller's).
    await Future.wait([
      SeedService.instance.seedIfNeeded(),
      SeedService.instance.seedIfNeeded(),
    ]);

    for (final id in retired) {
      expect(hive.exerciseBox.containsKey(id), isFalse, reason: '$id is retired');
    }
    for (final id in shipped) {
      expect(hive.exerciseBox.containsKey(id), isTrue, reason: '$id is shipped');
    }
    expect(hive.exerciseBox.containsKey(community), isTrue,
        reason: 'a community row is never touched');
    expect((hive.exerciseBox.get('E046') as Map)['name'], isNot('stale'),
        reason: 'the shipped row was rewritten by the bundle');
    expect(hive.exerciseBox.length, shipped.length + 1,
        reason: 'the bundle plus the one community row, nothing else');
    expect(hive.configBox.get('exercise_library_version') as int,
        greaterThan(1));
  });
}
