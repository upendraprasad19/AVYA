// test/contracts/custom_food_adopt_edit_switch_reads_test.dart
//
// OI-579 (plan docs/plans/custom-food-adopt-cloud-edit.md, removal OI-640): the
// adopt-edit switch `disable_custom_food_adopt_edit`
// (`SyncFlags.customFoodAdoptEditEnabled`) is read in exactly TWO places in
// lib/: `NutritionWriteService.adoptCloudFoodEdits` (the adoption) and the
// first-time record in `SyncService._restoreCustomFoods`. A third read, or one
// fewer, is a switch honoured in only part of the feature. Each read also has
// its own mutant in test/sync/custom_food_adopt_edit_test.dart (T14, T15).
//
// The scan skips lines that START with `//` (so a doc comment may name the
// getter) and the getter's own definition has no `SyncFlags.` prefix. A
// trailing comment that names `SyncFlags.customFoodAdoptEditEnabled` WOULD
// count as a read: keep the name out of trailing comments.
//
// Source-grep: PRESENCE of the count only (CLAUDE.md 4.4 rule 21); behaviour is
// pinned by the sync test.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, int> _reads(String name) {
  final out = <String, int>{};
  for (final f in Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))) {
    var n = 0;
    for (final line in f.readAsLinesSync()) {
      if (line.trimLeft().startsWith('//')) continue;
      n += 'SyncFlags.$name'.allMatches(line).length;
    }
    if (n > 0) out[f.path] = n;
  }
  return out;
}

void main() {
  test('the adopt-edit switch is read in exactly two places, in these files',
      () {
    expect(_reads('customFoodAdoptEditEnabled'), {
      'lib/core/services/nutrition_write_service.dart': 1,
      'lib/core/services/sync/sync_community.dart': 1,
    });
  });

  test('the adoption also honours the edit-sync switch, once (the new method '
      'does not copy the lock switch)', () {
    final src = File('lib/core/services/nutrition_write_service.dart')
        .readAsStringSync();
    final i = src.indexOf('Future<int> adoptCloudFoodEdits(');
    final body = src.substring(i, src.indexOf('/// APK Test #12.4', i));
    expect('SyncFlags.customFoodEditSyncEnabled'.allMatches(body).length, 1);
    expect(body.contains('customFoodLockEnabled'), isFalse);
    // The lock switch pin counts three reads in this file; unchanged.
    expect(_reads('customFoodLockEnabled')[
            'lib/core/services/nutrition_write_service.dart'],
        3);
  });
}
