// Programme step 7 (docs/plans/saved-food-values.md): the two cards that SHOW a
// saved food with a blank value, and the edit sheet that clears it.
//
// Mutants (each reddens a test below): the caption or a '?' column dropped from
// the AI breakdown card or the coach item view; the unknown macro prefilled with
// its stored 0 instead of blank; the hint not '?'; `stated:` dropped from the
// sheet's SAVE (a typed number then never clears a marker); the sheet stating a
// field the user left alone; a space or a sign accepted by the number fields.
library;

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_meal_items_view.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/ai_breakdown_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_number_input.dart';
import '../helpers/large_text.dart';

class _Notifier extends AiBreakdownNotifier {
  @override
  AiBreakdownData? build() => const AiBreakdownData(
        mealName: 'Shake and dal',
        totalKcal: 270,
        items: [
          AiFoodItem(
            name: 'Amul Shake',
            quantity: '250 ml',
            calories: 150,
            protein: '0g',
            carbs: '12g',
            fat: '0g',
            fiber: 0,
            quantityG: 250,
            unknown: ['protein', 'fat'],
          ),
          AiFoodItem(
            name: 'Dal',
            quantity: '1 katori',
            calories: 120,
            protein: '6g',
            carbs: '15g',
            fat: '3g',
            fiber: 4,
          ),
        ],
      );
}

Future<ProviderContainer> _pump(WidgetTester tester) async {
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [aiBreakdownProvider.overrideWith(() => _Notifier())],
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: AiBreakdownCard())),
        );
      }),
    ),
  );
  return container;
}

List<AiFoodItem> _items(ProviderContainer c) => c.read(aiBreakdownProvider)!.items;

void main() {
  group('AiBreakdownCard', () {
    testWidgets('a saved food with blank values says so: one caption, ? in its columns',
        (tester) async {
      await _pump(tester);
      expect(find.byKey(const Key('ai_item_unknown_caption')), findsOneWidget,
          reason: 'only the resolved item has a caption');
      expect(find.text('Protein and fat unknown, count as 0'), findsOneWidget);
      expect(find.text('?'), findsNWidgets(2), reason: 'PRO and FAT of the saved food only');
      expect(find.text('12g'), findsOneWidget, reason: 'the known carbs keep their number');
    });

    testWidgets('the edit sheet starts an unknown macro BLANK with the hint ?',
        (tester) async {
      await _pump(tester);
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      // calories, protein, carbs, fat, fiber
      expect(fields[1].controller!.text, '', reason: 'protein is unknown: blank, not 0');
      expect(fields[1].decoration!.hintText, '?');
      expect(fields[2].controller!.text, '12');
      expect(fields[2].decoration!.hintText, isNull);
      expect(fields[3].controller!.text, '', reason: 'fat is unknown too');
      expect(fields[3].decoration!.hintText, '?');
    });

    testWidgets('an untouched SAVE keeps both markers and stores 0', (tester) async {
      final c = await _pump(tester);
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      final item = _items(c).first;
      expect(item.unknown, ['protein', 'fat']);
      expect(item.protein, '0g');
      expect(item.quantityG, 250.0);
    });

    testWidgets('a typed number clears only its own field', (tester) async {
      final c = await _pump(tester);
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '8');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      final item = _items(c).first;
      expect(item.unknown, ['fat'], reason: 'protein was stated, fat was not');
      expect(item.protein, '8g');
      expect(find.text('Fat unknown, counts as 0'), findsOneWidget);
    });

    testWidgets('a typed 0 is a statement; a space or a sign is refused '
        '(number-field 3b: the field keeps its text, nothing is cut)',
        (tester) async {
      final c = await _pump(tester);
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), ' 5');
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text, '',
          reason: 'refused: the blank unknown protein stays blank');
      await tester.enterText(find.byType(TextField).at(3), '-3');
      expect(tester.widget<TextField>(find.byType(TextField).at(3)).controller!.text, '');
      await tester.enterText(find.byType(TextField).at(3), '0');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      expect(_items(c).first.unknown, ['protein'],
          reason: 'fat was stated (0); the refused protein was not');
      expect(_items(c).first.fat, '0g');
    });

    testWidgets('every number field is the shared field with no decimals',
        (tester) async {
      await _pump(tester);
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      final numbers = tester.widgetList<WardNumberInput>(find.byType(WardNumberInput)).toList();
      expect(numbers, hasLength(5));
      expect(numbers.map((n) => n.maxIntDigits), [5, 4, 4, 4, 3]);
      expect(numbers.every((n) => n.maxDecimals == 0), isTrue);
      expect(numbers.last.last, isTrue, reason: 'Done on fiber');
      for (final f in fields.skip(fields.length - 5)) {
        expect(f.inputFormatters!.any((x) => x is NumberInputFormatter), isTrue);
      }
    });
  });

  group('CoachMealItemsView', () {
    Widget host(List<FoodItem> items) => MaterialApp(
          home: Scaffold(
            body: CoachMealItemsView(
              items: items,
              totalKcal: 270,
              totalProtein: 6,
              slot: 'Snacks',
              showGrams: false,
            ),
          ),
        );

    testWidgets('an unknown macro prints ? and a caption; a known food does not', (tester) async {
      await tester.pumpWidget(host(const [
        FoodItem(
          name: 'Amul Shake',
          quantityG: 250,
          calories: 150,
          protein: 0,
          carbs: 12,
          fat: 0,
          fiber: 0,
          unknown: ['protein', 'fat'],
        ),
        FoodItem(name: 'Dal', quantityG: 100, calories: 120, protein: 6, carbs: 15, fat: 3, fiber: 4),
      ]));
      expect(find.byKey(const Key('coach_meal_item_unknown_0')), findsOneWidget);
      expect(find.byKey(const Key('coach_meal_item_unknown_1')), findsNothing);
      expect(find.text('?'), findsNWidgets(2));
      expect(find.text('12g'), findsOneWidget);
      expect(find.text('6g'), findsOneWidget);
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the AI breakdown card, its LOGGING TO line and each food stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await _pump(tester);
      await tester.pump();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.text('LOGGING TO'), findsOneWidget);
    expect(find.text('Amul Shake'), findsOneWidget);
    expect(find.text('KCAL'), findsNWidgets(2));
    expect(textsPastTheEdge(tester), isEmpty);
    // the five numbers of a food go UNDER its name, not beside it
    final name = tester.getBottomRight(find.text('Amul Shake'));
    expect(tester.getTopLeft(find.text('PRO').first).dy,
        greaterThanOrEqualTo(name.dy - 0.5));
    expect(tester.getBottomRight(find.text('KCAL').first).dx, lessThanOrEqualTo(320));
  });
}
