// test/contracts/custom_food_lock_switch_reads_test.dart
//
// Programme step 4c (OI-588, docs/plans/custom-food-lock.md 2.7): the lock
// switch `disable_custom_food_lock` (`SyncFlags.customFoodLockEnabled`) is read
// in exactly FIVE places in lib/, no more and no fewer (the 6b precedent pins an
// exact count): the writer's edit, the writer's delete, adoption (all in
// `nutrition_write_service.dart`), the push projection (`sync_community.dart`)
// and `CustomFoodNotifier.isCustomFoodLocked` (`nutrition_provider.dart`). The
// sheet never reads it. Each read also has its own mutant in the behavioural
// tests (a switch honoured in only one place reddens one of them).
//
// Source-grep: PRESENCE of the count only (CLAUDE.md 4.4 rule 21); behaviour is
// pinned by custom_food_lock_behavioral_test.dart and custom_food_lock_sync_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, int> _reads() {
  final out = <String, int>{};
  for (final f in Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))) {
    var n = 0;
    for (final line in f.readAsLinesSync()) {
      final t = line.trimLeft();
      if (t.startsWith('//')) continue;
      n += 'SyncFlags.customFoodLockEnabled'.allMatches(line).length;
    }
    if (n > 0) out[f.path] = n;
  }
  return out;
}

void main() {
  test('the lock switch is read in exactly five places, in these files', () {
    final r = _reads();
    expect(r, {
      'lib/core/services/nutrition_write_service.dart': 3,
      'lib/core/services/sync/sync_community.dart': 1,
      'lib/features/nutrition/providers/nutrition_provider.dart': 1,
    });
  });

  test('the sheet and the rules file never read the switch', () {
    for (final p in const [
      'lib/features/nutrition/widgets/custom_food_sheet.dart',
      'lib/core/services/custom_food_rules.dart',
    ]) {
      final code = File(p)
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code.contains('customFoodLockEnabled'), isFalse,
          reason: '$p reads the switch (the notifier is the one read for the sheet)');
    }
  });
}
