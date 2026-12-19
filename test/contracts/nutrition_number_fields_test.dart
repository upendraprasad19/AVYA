// number-field 3b (2026-12-14, plan docs/plans/number-field-3b.md): the
// nutrition and sleep number fields on the shared field, and the bugs the
// field inventory found.
//   * 2d8e5b: the diet plan portion box and the amount added disagreed
//     (`5000` in the box added 2000 g; `0` added 1 g).
//   * 4f7a3c: edit macros and the scan editor accepted a sign or a word
//     (`-5` logged a negative macro; `Infinity` reached `.round()`, which
//     throws).
//   * 8b2e6d: the manual sleep sheet's Save silently did nothing on a bad
//     value.
// The custom food comma (6a1c4f) is pinned in
// test/widgets/custom_food_values_sheet_test.dart.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/widgets/diet_plan_portion_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/edit_macros_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/scan_meal_section.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_button.dart';

Map<String, dynamic> _row({num stdG = 150}) => {
      'id': 'x1',
      'name': 'Test food',
      'standard_serving_g': stdG,
      'standard_serving_desc': '1 bowl',
      'calories_per_100g': 120,
      'calories_std': 180,
      'protein_per_100g': 5,
      'carbs_per_100g': 20,
      'fat_per_100g': 2,
    };

class _FakeSubscription extends SubscriptionInfoNotifier {
  @override
  SubscriptionInfoData build() => const SubscriptionInfoData(isPro: true);
}

class _ScanWithResult extends ScanMealNotifier {
  @override
  ScanMealState build() => const ScanMealState(result: {
        'meal_name': 'Lunch',
        'items': [
          {'name': 'Rice', 'calories': 200, 'protein': 4, 'carbs': 44, 'fat': 1},
        ],
      });
}

void main() {
  group('diet plan portion (2d8e5b)', () {
    DietPlanFoodItem? added;
    var popped = false;

    Future<void> pump(WidgetTester tester, {num stdG = 150}) async {
      added = null;
      popped = false;
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                added = await Navigator.of(context).push<DietPlanFoodItem>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                        body: DietPlanPortionSheet(row: _row(stdG: stdG), role: null)),
                  ),
                );
                popped = true;
              },
              child: const Text('OPEN'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
    }

    Finder grams() => find.byKey(const ValueKey('diet_portion_grams'));
    FilledButton add(WidgetTester t) =>
        t.widget<FilledButton>(find.byKey(const ValueKey('diet_portion_add')));
    double opacity(WidgetTester t, String k) =>
        t.widget<Opacity>(find.byKey(ValueKey(k))).opacity;

    testWidgets('5000 g in the box disables Add and adds nothing; the suffix '
        'warns and the macro line dims', (tester) async {
      await pump(tester);
      await tester.enterText(grams(), '5000');
      await tester.pump();
      expect(tester.widget<TextField>(grams()).controller!.text, '5000',
          reason: 'the box keeps what was typed (nothing is clamped)');
      expect(add(tester).onPressed, isNull);
      expect(tester.widget<TextField>(grams()).decoration!.suffixStyle!.color,
          AppColors.warn);
      expect(opacity(tester, 'diet_portion_macros_opacity'), 0.45);
      expect(opacity(tester, 'diet_portion_name_opacity'), 0.45);
      await tester.tap(find.byKey(const ValueKey('diet_portion_add')));
      await tester.pumpAndSettle();
      expect(popped, isFalse);
    });

    testWidgets('an out-of-range box keeps the last valid amount on the '
        'macro line (never the clamped one)', (tester) async {
      await pump(tester);
      String line() => tester
          .widget<Text>(find.descendant(
              of: find.byKey(const ValueKey('diet_portion_macros_opacity')),
              matching: find.byType(Text)))
          .data!;
      await tester.enterText(grams(), '300');
      await tester.pump();
      final at300 = line();
      await tester.enterText(grams(), '2000');
      await tester.pump();
      final at2000 = line();
      expect(at2000, isNot(at300), reason: 'the line follows a valid amount');
      await tester.enterText(grams(), '300');
      await tester.pump();
      await tester.enterText(grams(), '5000');
      await tester.pump();
      expect(line(), at300,
          reason: '5000 is out of range: the line keeps 300 g, not 2000 g');
    });

    testWidgets('0 and an empty box disable Add', (tester) async {
      await pump(tester);
      for (final t in ['0', '']) {
        await tester.enterText(grams(), t);
        await tester.pump();
        expect(add(tester).onPressed, isNull, reason: '"$t"');
      }
    });

    testWidgets('1500 g adds 1500 g; the edges 1 and 2000 are in range',
        (tester) async {
      await pump(tester);
      for (final t in ['1', '2000']) {
        await tester.enterText(grams(), t);
        await tester.pump();
        expect(add(tester).onPressed, isNotNull, reason: t);
        expect(opacity(tester, 'diet_portion_macros_opacity'), 1.0);
        expect(tester.widget<TextField>(grams()).decoration!.suffixStyle!.color,
            AppColors.textDim);
      }
      await tester.enterText(grams(), '2001');
      await tester.pump();
      expect(add(tester).onPressed, isNull, reason: '2001 is over the cap');
      await tester.enterText(grams(), '1500');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('diet_portion_add')));
      await tester.pumpAndSettle();
      expect(added, isNotNull);
      expect(added!.servingG, closeTo(1500, 0.5));
    });

    testWidgets('a serving under 0.5 g opens with text "0" and Add enabled '
        '(judged on the sheet\'s own value until the first edit)',
        (tester) async {
      await pump(tester, stdG: 0.4);
      expect(tester.widget<TextField>(grams()).controller!.text, '0');
      expect(add(tester).onPressed, isNotNull);
    });

    testWidgets('a stepper tap after an out-of-range edit is valid again',
        (tester) async {
      await pump(tester);
      await tester.enterText(grams(), '5000');
      await tester.pump();
      expect(add(tester).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('diet_portion_minus')));
      await tester.pump();
      expect(add(tester).onPressed, isNotNull);
    });
  });

  group('manual sleep (8b2e6d)', () {
    double? saved;

    Future<void> pump(WidgetTester tester, {double? initial}) async {
      saved = null;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: ManualSleepSheet(
                      initialHours: initial,
                      onSave: (h, _) => saved = h,
                    ),
                  ),
                ),
              ),
              child: const Text('OPEN'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
    }

    Finder hours() => find.byKey(const ValueKey('manual_sleep_hours'));
    WardButton save(WidgetTester t) =>
        t.widget<WardButton>(find.byKey(const ValueKey('manual_sleep_save')));
    Color? helperColor(WidgetTester t) => t
        .widget<InputDecorator>(find.descendant(
            of: hours(), matching: find.byType(InputDecorator)).first)
        .decoration
        .helperStyle
        ?.color;

    testWidgets('empty: Save disabled, no warning', (tester) async {
      await pump(tester);
      expect(save(tester).onPressed, isNull);
      expect(helperColor(tester), isNot(AppColors.warn));
    });

    testWidgets('0 and 24.1: Save disabled and the range line warns',
        (tester) async {
      await pump(tester);
      for (final t in ['0', '24.1']) {
        await tester.enterText(hours(), t);
        await tester.pump();
        expect(save(tester).onPressed, isNull, reason: t);
        expect(helperColor(tester), AppColors.warn, reason: t);
      }
    });

    testWidgets('a comma keypad: "7,5" saves 7.5; 24 saves', (tester) async {
      await pump(tester);
      await tester.enterText(hours(), '7,5');
      await tester.pump();
      expect(tester.widget<TextField>(hours()).controller!.text, '7.5');
      expect(helperColor(tester), isNot(AppColors.warn));
      save(tester).onPressed!();
      await tester.pumpAndSettle();
      expect(saved, 7.5);
      await pump(tester);
      await tester.enterText(hours(), '24');
      await tester.pump();
      save(tester).onPressed!();
      await tester.pumpAndSettle();
      expect(saved, 24.0);
    });

    test('the pure rule', () {
      expect(manualSleepHoursOf('7.5'), 7.5);
      expect(manualSleepHoursOf('7,5'), 7.5);
      expect(manualSleepHoursOf('24'), 24.0);
      for (final t in ['', '.', '0', '24.1', '-5', '1e1', 'Infinity', 'NaN']) {
        expect(manualSleepHoursOf(t), isNull, reason: t);
      }
    });
  });

  group('edit macros never takes a sign or a word (4f7a3c)', () {
    const initial = {
      'calories': '300',
      'protein': '20',
      'carbs': '30',
      'fat': '10',
      'fiber': '4',
    };

    test('the save plan reads -5, 1e9 and Infinity as no value (0)', () {
      for (final bad in ['-5', '1e9', 'Infinity', 'NaN']) {
        final plan = editMacrosSavePlan(
          initial: initial,
          current: {...initial, 'calories': bad, 'protein': bad, 'fiber': bad},
          unknown: const [],
        );
        expect(plan.calories, 0, reason: bad);
        expect(plan.protein, 0, reason: bad);
        expect(plan.fiber, 0, reason: bad);
        expect(plan.calories.isFinite, isTrue);
      }
    });

    test('an untouched field keeps its prefill value, even a legacy negative '
        '(B-pass P2-1); a changed field is parsed', () {
      final legacy = {...initial, 'fat': '-5'};
      final untouched = editMacrosSavePlan(
        initial: legacy,
        current: {...legacy, 'calories': '320'},
        unknown: const [],
      );
      expect(untouched.fat, -5,
          reason: 'only calories changed: the stored -5 is not zeroed');
      expect(untouched.calories, 320);
      final changed = editMacrosSavePlan(
        initial: legacy,
        current: {...legacy, 'fat': '7'},
        unknown: const [],
      );
      expect(changed.fat, 7);
    });

    test('typedFields: a sign, an exponent or a word is no statement', () {
      for (final bad in ['-5', '+5', '1e9', 'Infinity', 'NaN']) {
        expect(
            typedFields(initial: const {'protein': ''}, current: {'protein': bad}),
            isEmpty,
            reason: bad);
      }
      expect(typedFields(initial: const {'protein': ''}, current: const {'protein': '7'}),
          {'protein'});
    });

    test('an unknown field with a sign typed over its blank keeps the marker',
        () {
      final plan = editMacrosSavePlan(
        initial: {...initial, 'protein': ''},
        current: {...initial, 'protein': '-5'},
        unknown: const ['protein'],
      );
      expect(plan.protein, isNull, reason: 'still unknown, left out');
      expect(plan.stated, isEmpty);
    });
  });

  group('scan editor never takes a sign or a word (4f7a3c)', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          scanMealProvider.overrideWith(_ScanWithResult.new),
          scanMealRemainingProvider.overrideWithValue(5),
          subscriptionInfoProvider.overrideWith(_FakeSubscription.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: ScanMealSection())),
        ),
      ));
      await tester.pump();
    }

    testWidgets('kcal: "-5", "1e9" and "Infinity" are refused, "212,5" reads '
        '212.5', (tester) async {
      await pump(tester);
      final kcal = find.widgetWithText(TextField, '200');
      expect(kcal, findsOneWidget);
      final ctrl = tester.widget<TextField>(kcal).controller!;
      for (final bad in ['-5', '1e9', 'Infinity']) {
        await tester.enterText(find.byWidgetPredicate(
            (w) => w is TextField && identical(w.controller, ctrl)), bad);
        await tester.pump();
        expect(ctrl.text, '200', reason: bad);
      }
      await tester.enterText(find.byWidgetPredicate(
          (w) => w is TextField && identical(w.controller, ctrl)), '212,5');
      await tester.pump();
      expect(ctrl.text, '212.5');
      expect(tester.takeException(), isNull);
    });
  });
}
