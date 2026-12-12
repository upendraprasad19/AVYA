// test/contracts/move_meal_wiring_test.dart
//
// Programme step 5b (docs/plans/move-meal-item.md; B-pass seat B findings 2):
// what the sheet test cannot see because it injects everything by hand.
//   * MoveMealFlags (the kill switch) on a real config box,
//   * moveMealOwnerChanged (the pure owner rule the screen's closures use),
//   * PRESENCE pins over nutrition_screen.dart: the MOVE chip callback, the
//     long-press item, the flag read, the owner guard on BOTH closures and the
//     argument order of the writer call (source-grep pins count for presence
//     only; the behaviour is in move_meal_item_behavioral_test.dart and
//     move_meal_sheet_test.dart).
//
// Mutants (each reddens a test below): the flag read hard-coded true; the flag
// polarity inverted; the owner rule inverted or its null term dropped; the
// onMove callback unwired; the 'move' menu case removed; an owner guard missing
// from one closure; expectedKcal/expectedName swapped in the writer call.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/nutrition/services/move_meal_flags.dart';
import 'package:icanbefitter/features/nutrition/widgets/move_meal_sheet.dart';

import '../helpers/dart_source_slice.dart';
import '../nutrition_write_service/helpers/nws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('moveMealOwnerChanged (the owner rule)', () {
    test('same owner: not changed', () {
      expect(moveMealOwnerChanged('a', 'a'), isFalse);
    });
    test('another owner, or none now: changed', () {
      expect(moveMealOwnerChanged('a', 'b'), isTrue);
      expect(moveMealOwnerChanged('a', null), isTrue);
    });
    test('no owner at open: changed (no box to move rows in)', () {
      expect(moveMealOwnerChanged(null, null), isTrue);
      expect(moveMealOwnerChanged(null, 'a'), isTrue);
    });
  });

  group('MoveMealFlags.perFoodEnabled', () {
    test('an unopened config box reads as ENABLED (unit tests have no Hive)',
        () {
      expect(MoveMealFlags.perFoodEnabled, isTrue);
    });

    group('on a real config box', () {
      setUp(nwsTestSetup);
      tearDown(nwsTestTeardown);

      test('absent = on; true = off; false = on', () async {
        final cfg = HiveService.instance.configBox;
        await cfg.delete(MoveMealFlags.disableKey);
        expect(MoveMealFlags.perFoodEnabled, isTrue);
        await cfg.put(MoveMealFlags.disableKey, true);
        expect(MoveMealFlags.perFoodEnabled, isFalse);
        await cfg.put(MoveMealFlags.disableKey, false);
        expect(MoveMealFlags.perFoodEnabled, isTrue);
        expect(MoveMealFlags.disableKey, 'disable_move_meal_item');
      });
    });
  });

  group('nutrition_screen.dart wiring (presence pins)', () {
    late String src;
    late String body;
    setUpAll(() {
      src = stripDartComments(
          File('lib/features/nutrition/screens/nutrition_screen.dart')
              .readAsStringSync());
      body = functionBody(src, 'Future<void> _showMoveSheet(');
    });

    test('the card gets onMove and the long-press menu has a move case', () {
      expect(src, contains('onMove: (meal) => _showMoveSheet(context, meal)'));
      expect(src, contains("Navigator.pop(ctx, 'move')"));
      final menuCase = RegExp(r"case 'move':\s*await _showMoveSheet\(context, meal\)");
      expect(menuCase.hasMatch(src), isTrue);
    });

    test('the sheet gets the kill switch from MoveMealFlags', () {
      expect(body, contains('perFoodEnabled: MoveMealFlags.perFoodEnabled'));
    });

    test('BOTH writer closures sit behind the owner guard', () {
      expect(body, contains('moveMealOwnerChanged('));
      expect(body, contains('HiveUserSession.currentOwnerHash'));
      expect(countOf(body, 'ownerGuard() ??'), 2);
      expect(body, contains("WriteResult.invalid('owner_changed'"));
    });

    test('the writer call passes every argument through under its own name',
        () {
      for (final a in [
        'logKey: logKey',
        'itemIndex: itemIndex',
        'newMealType: newMealType',
        'expectedName: expectedName',
        'expectedQuantityG: expectedQuantityG',
        'expectedKcal: expectedKcal',
      ]) {
        expect(body, contains(a), reason: a);
      }
      expect(body, contains('.moveMealItem('));
      expect(body, contains('.moveMealLog(logKey: logKey, newMealType: newMealType)'));
    });
  });
}
