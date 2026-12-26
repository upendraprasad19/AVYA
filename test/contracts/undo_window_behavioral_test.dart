// OI-676 (diagnose 2026-12-11-snackbar-action-persist-*.md), part 2: a late
// UNDO must restore nothing.
//
// Writer: lib/core/services/nutrition_write_service.dart deleteLog
//   (`_rememberDeleteOwner` stamps the delete time).
// Readers: restoreLastDeleted (nutrition_screen.dart UNDO, 10 s bar) and
//   restoreFoodLog (nutrition_screen.dart UNDO, 5 s bar), both through
//   `_deleteOwnedByCurrentOwner` -> `_undoWindowOpen`.
//
// Before the fix the stash had no lifetime: with the persistent bar a tap
// hours later put the old row back (founder walk 2026-12-11,
// nlog_2026-12-11_lunch_b9b6dcf7 came back with its original id).
//
// Real Hive (nws_test_setup). The window clock is the `undoNow` seam.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

const _rice = FoodItem(
  name: 'Rice',
  quantityG: 150,
  calories: 200,
  protein: 4,
  carbs: 44,
  fat: 0,
  fiber: 1,
);

final _day = DateTime(2026, 12, 11, 13);

Future<String> _log() async {
  final r = await NutritionWriteService.instance.logMeal(
    date: _day,
    mealType: 'lunch',
    items: const [_rice],
    source: NutritionWriteSource.manualSearch,
  );
  expect(r.success, isTrue, reason: '${r.errorMessage}');
  return r.logKey!;
}

List<String> _nlogKeys() => HiveService.instance.nutritionBox.keys
    .map((k) => k.toString())
    .where((k) => k.startsWith('nlog_'))
    .toList()
  ..sort();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var now = DateTime(2026, 12, 11, 13, 0, 0);

  setUp(() async {
    await nwsTestSetup();
    for (final name in [
      HiveService.configBoxName,
      HiveService.migrationBoxName,
    ]) {
      if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    }
    SyncService.pausedForSimulation = true;
    now = DateTime(2026, 12, 11, 13, 0, 0);
    NutritionWriteService.undoNow = () => now;
  });

  tearDown(() async {
    NutritionWriteService.undoNow = DateTime.now;
    SyncService.pausedForSimulation = false;
    await nwsTestTeardown();
  });

  group('restoreLastDeleted (the 10 s bar)', () {
    test('inside the window it restores; after the window it refuses and '
        'writes nothing', () async {
      final fresh = await _log();
      await NutritionWriteService.instance
          .deleteLog(logKey: fresh, allowUndo: true, writeAuditLog: false);
      now = now.add(const Duration(seconds: 20));
      final ok = await NutritionWriteService.instance
          .restoreLastDeleted(expectedKey: fresh);
      expect(ok.success, isTrue, reason: 'inside the window UNDO still works');
      expect(_nlogKeys(), [fresh]);

      // The case from the founder walk: deleted, bar never went away, tapped
      // much later.
      final old = fresh; // the restored row, deleted a second time
      await NutritionWriteService.instance
          .deleteLog(logKey: old, allowUndo: true, writeAuditLog: false);
      expect(_nlogKeys(), isEmpty);
      now = now.add(const Duration(hours: 3));
      final late = await NutritionWriteService.instance
          .restoreLastDeleted(expectedKey: old);
      expect(late.success, isFalse, reason: 'a 3 h old UNDO must refuse');
      expect(_nlogKeys(), isEmpty, reason: 'and must write nothing');
    });

    test('the edge: 30 s restores, 31 s does not', () async {
      final a = await _log();
      await NutritionWriteService.instance
          .deleteLog(logKey: a, allowUndo: true, writeAuditLog: false);
      now = now.add(NutritionWriteService.kUndoWindow);
      expect(
          (await NutritionWriteService.instance
                  .restoreLastDeleted(expectedKey: a))
              .success,
          isTrue);

      final b = await _log();
      await NutritionWriteService.instance
          .deleteLog(logKey: b, allowUndo: true, writeAuditLog: false);
      now = now.add(NutritionWriteService.kUndoWindow +
          const Duration(seconds: 1));
      expect(
          (await NutritionWriteService.instance
                  .restoreLastDeleted(expectedKey: b))
              .success,
          isFalse);
    });

    test('a clock stepped BACK after the delete reads as expired, never as a '
        'frozen window (class 2.140)', () async {
      final a = await _log();
      await NutritionWriteService.instance
          .deleteLog(logKey: a, allowUndo: true, writeAuditLog: false);
      now = now.subtract(const Duration(hours: 1));
      final r = await NutritionWriteService.instance
          .restoreLastDeleted(expectedKey: a);
      expect(r.success, isFalse);
      expect(_nlogKeys(), isEmpty);
    });
  });

  group('restoreFoodLog (the 5 s bar, a caller-held copy)', () {
    test('inside the window it restores; after it, nothing is written',
        () async {
      final key = await _log();
      final copy = Map<String, dynamic>.from(
          HiveService.instance.nutritionBox.get(key) as Map);
      await NutritionWriteService.instance
          .deleteLog(logKey: key, allowUndo: false, writeAuditLog: false);
      now = now.add(const Duration(seconds: 4));
      expect(
          (await NutritionWriteService.instance.restoreFoodLog(copy)).success,
          isTrue);
      expect(_nlogKeys(), [key]);

      await NutritionWriteService.instance
          .deleteLog(logKey: key, allowUndo: false, writeAuditLog: false);
      now = now.add(const Duration(hours: 2));
      final late = await NutritionWriteService.instance.restoreFoodLog(copy);
      expect(late.success, isFalse);
      expect(_nlogKeys(), isEmpty);
    });
  });
}
