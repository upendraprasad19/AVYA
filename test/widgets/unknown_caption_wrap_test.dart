// OI-655: the unknown-values caption ("Protein, carbs and fat unknown, count as
// 0") wraps; it is no longer cut to "Protein, carbs and fat u...".
//
// HONEST ABOUT THE FONT: widget tests render the Ahem test font (the app's DM
// Sans is not bundled in pubspec), so a width measured here is Ahem's. What this
// pins is STRUCTURE: the caption is a Text with no maxLines and no ellipsis, on
// the AI card it sits on its OWN full-width line (wider than the name column
// beside the macro columns), it wraps rather than clips, at 390 px and at text
// scale 1.0 and 1.3. The DM Sans figure for the real font is in the diagnose doc.
//
// Mutants: `maxLines: 1` + ellipsis put back (either card); the AI card's
// caption moved back into the row's Expanded name column.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_meal_items_view.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/ai_breakdown_card.dart';

const _all = ['protein', 'carbs', 'fat'];

/// The card's "LOGGING TO" chip defaults to the slot for the WALL CLOCK
/// (`MealTypeNotifier.build` -> `inferMealSlot(DateTime.now())`). This test is
/// about the caption, not that chip row, so the slot is pinned: unpinned, the
/// 9-letter label `BREAKFAST` (05:00 - 10:30 IST) overflowed the row by 22 px in
/// the Ahem test font at text scale 1.3 and CI went red every morning while it
/// stayed green the rest of the day (OI-348 walk, 2026-12-13, diagnose
/// b76754). Lunch, dinner and snack pass at any hour.
class _PinnedSlot extends MealTypeNotifier {
  @override
  String build() => 'lunch';
}

class _Notifier extends AiBreakdownNotifier {
  @override
  AiBreakdownData? build() => const AiBreakdownData(
        mealName: 'Shake',
        totalKcal: 150,
        items: [
          AiFoodItem(
            name: 'Amul Shake',
            quantity: '250 ml',
            calories: 150,
            protein: '0g',
            carbs: '0g',
            fat: '0g',
            fiber: 0,
            quantityG: 250,
            unknown: _all,
          ),
        ],
      );
}

Future<void> _setUp(WidgetTester tester, double scale) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _expectWraps(WidgetTester tester, Finder caption) {
  final text = tester.widget<Text>(caption);
  expect(text.maxLines, isNull, reason: 'no line clamp');
  expect(text.overflow, isNot(TextOverflow.ellipsis));
  expect(text.data, loggedUnknownItemCaption(_all));
  final render = tester.renderObject<RenderParagraph>(caption);
  expect(render.didExceedMaxLines, isFalse);
  final lines = render.getFullHeightForCaret;
  expect(lines, isNotNull);
  final lineCount = render
      .getBoxesForSelection(TextSelection(
          baseOffset: 0, extentOffset: text.data!.length))
      .map((b) => b.top.round())
      .toSet()
      .length;
  expect(lineCount, greaterThan(1),
      reason: 'the longest caption (${text.data!.length} characters) is laid '
          'out on more than one line instead of being cut');
}

void main() {
  for (final scale in [1.0, 1.3]) {
    group('text scale $scale at 390 px', () {
      testWidgets('AiBreakdownCard: the caption is a full-width line under the '
          'row and wraps', (tester) async {
        await _setUp(tester, scale);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            aiBreakdownProvider.overrideWith(() => _Notifier()),
            mealTypeProvider.overrideWith(() => _PinnedSlot()),
          ],
          child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: AiBreakdownCard())),
          ),
        ));
        final caption = find.byKey(const Key('ai_item_unknown_caption'));
        expect(caption, findsOneWidget);
        _expectWraps(tester, caption);
        // OUTSIDE the name column: wider than the item name beside the macros
        final nameWidth = tester.getSize(find.text('Amul Shake')).width;
        final captionWidth = tester.getSize(caption).width;
        expect(captionWidth, greaterThan(nameWidth + 40),
            reason: 'the caption has the whole row width, not the squeezed '
                'name column');
        // and the name and quantity keep their single line
        expect(tester.widget<Text>(find.text('Amul Shake')).maxLines, 1);
        expect(tester.widget<Text>(find.text('250 ml')).maxLines, 1);
      });

      testWidgets('CoachMealItemsView: the caption wraps', (tester) async {
        await _setUp(tester, scale);
        await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
            body: CoachMealItemsView(
              items: [
                FoodItem(
                  name: 'Amul Shake',
                  quantityG: 250,
                  calories: 150,
                  protein: 0,
                  carbs: 0,
                  fat: 0,
                  fiber: 0,
                  unknown: _all,
                ),
              ],
              totalKcal: 150,
              totalProtein: 0,
              slot: 'Snacks',
              showGrams: false,
            ),
          ),
        ));
        _expectWraps(tester, find.byKey(const Key('coach_meal_item_unknown_0')));
      });
    });
  }
}
