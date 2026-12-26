// The coach card's cheat sheet names only foods the user eats, with the numbers
// of the app's own food list. It told a vegetarian to have chicken, and said 25g
// for a scoop the food list logs as 24g.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/features/nutrition/services/protein_cheat_sheet.dart';
import 'package:icanbefitter/features/home/widgets/ai_insight_card.dart';

void main() {
  final raw = jsonDecode(
      File('assets/data/food_database.json').readAsStringSync());
  final foods = {
    for (final f in (raw is List ? raw : (raw as Map)['foods'] as List)
        .cast<Map<String, dynamic>>())
      f['name'] as String: f,
  };

  for (final type in FoodType.values) {
    test('${type.label}: foods of the list, their numbers, and eaten', () {
      final examples = proteinExamplesFor(type);
      expect(examples.length, greaterThanOrEqualTo(3));
      for (final e in examples) {
        final food = foods[e.food];
        expect(food, isNotNull, reason: e.food);
        expect(e.protein,
            ((food!['protein_per_100g'] as num) * e.grams / 100).round(),
            reason: e.label);
        // "2 eggs" and "200g paneer" mean the grams the number is made of.
        final said = RegExp(r'^(\d+)(g)? ').firstMatch(e.label)!;
        final unit = said[2] == 'g' ? 1 : food['standard_serving_g'] as num;
        expect(int.parse(said[1]!) * unit, e.grams, reason: e.label);
        if (type == FoodType.vegan) {
          expect(food['is_vegan'], isTrue, reason: e.label);
        } else if (type == FoodType.veg) {
          expect(food['is_veg'], isTrue, reason: e.label);
        } else if (type == FoodType.eggetarian) {
          expect(food['is_veg'] == true || e.food.startsWith('Egg'), isTrue,
              reason: e.label);
        } else if (type == FoodType.pescatarian) {
          expect(e.food.contains('Chicken'), isFalse);
        }
      }
    });
  }

  testWidgets('the card shows the sheet of the food type it is given',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AiInsightCard(
                cheatSheet:
                    proteinCheatSheetOf({'diet_preference': 'vegan'})))));
    expect(find.textContaining('tofu', findRichText: true), findsOneWidget);
    expect(find.textContaining('chicken', findRichText: true), findsNothing);
  });

  test('Home gives the card the profile\'s food type', () {
    final src =
        File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    final at = src.indexOf('return AiInsightCard(');
    expect(at, greaterThan(0));
    expect(src.substring(at, src.indexOf(');\n  }', at)),
        contains('select(proteinCheatSheetOf)'));
  });
}
