// The photo scan keeps the amount the AI saw, but only for a food the user left
// as it was (docs/plans/food-amount-text.md, task 2): the scan screen does not
// show the amount, so a corrected food must not keep a wrong one unseen. The
// REAL editor and SAVE on real Hive; one boot per file.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/scan_meal_section.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

Map<String, dynamic> _food(Map<String, dynamic> over) => {
      'name': 'Roti', 'quantity': '1 roti', 'calories': 101, 'protein': 3,
      'carbs': 21, 'fat': 2, 'fiber': 4, ...over,
    };

void main() {
  final rig = RealScreenBoot('scan_amount_');
  rig.install();

  testWidgets('kept while untouched, gone once any of the six fields changes',
      (tester) async {
    await rig.boot(
      tester,
      home: const Scaffold(
          body: SingleChildScrollView(child: ScanMealSection())),
      profile: kPlanOnlyState.profile,
      size: const Size(700, 3000),
    );
    final c = rig.containerOf(tester, find.byType(ScanMealSection));
    final box = HiveService.instance.nutritionBox;

    /// Scans [food], types [edit] (old text -> new text), saves, and returns
    /// the stored amount of the first food.
    Future<Object?> saved(Map<String, dynamic> food,
        {(String, String)? edit}) async {
      unawaited(box.clear());
      await rig.settle(tester);
      c.read(scanMealProvider.notifier).state = ScanMealState(result: {
        'meal_name': 'Thali',
        'items': [food],
      });
      await tester.pump();
      if (edit != null) {
        final field = find.widgetWithText(TextField, edit.$1);
        expect(field, findsOneWidget, reason: '${edit.$1} is one field');
        await tester.enterText(field, edit.$2);
        await tester.pump();
      }
      await tester.tap(find.text('SAVE'));
      await rig.settle(tester);
      expect(tester.takeException(), isNull);
      final rows = [
        for (final v in box.values)
          if (v is Map && v['items'] is List) v,
      ];
      expect(rows, hasLength(1), reason: 'the scan was saved');
      await tester.pump(const Duration(seconds: 3)); // the "saved" bar
      return ((rows.single['items'] as List).first as Map)['amount_text'];
    }

    // The macro fields are folded away until the row is opened.
    Future<void> openMacros() async {
      final open = find.byIcon(Icons.expand_more);
      if (open.evaluate().isNotEmpty) {
        await tester.tap(open.first);
        await tester.pump();
      }
    }

    expect(await saved(_food({})), '1 roti');
    expect(await saved(_food({'fiber': null})), '1 roti',
        reason: 'a missing value shows as an empty field');
    expect(await saved(_food({'fat': 0})), '1 roti');
    expect(await saved(_food({'calories': 0})), '1 roti',
        reason: 'the calories are then worked out from the macros');
    expect(await saved(_food({'quantity': null})), isNull);

    expect(await saved(_food({}), edit: ('Roti', 'Paratha')), isNull);
    expect(await saved(_food({}), edit: ('101', '202')), isNull);
    for (final (from, to) in [('3', '6'), ('21', '42'), ('2', '5'), ('4', '8')]) {
      unawaited(box.clear());
      await rig.settle(tester);
      c.read(scanMealProvider.notifier).state = ScanMealState(result: {
        'meal_name': 'Thali',
        'items': [_food({})],
      });
      await tester.pump();
      await openMacros();
      await tester.enterText(find.widgetWithText(TextField, from), to);
      await tester.pump();
      await tester.tap(find.text('SAVE'));
      await rig.settle(tester);
      final row = box.values.whereType<Map>().singleWhere(
          (v) => v['items'] is List);
      expect(((row['items'] as List).first as Map).containsKey('amount_text'),
          isFalse,
          reason: '$from was changed to $to');
      await tester.pump(const Duration(seconds: 3));
    }
  });
}
