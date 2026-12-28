// AS4b-2 (docs/plans/athlete-state-as4b2-usual-foods.md, D1): which catalog
// foods a logged name stands for, on the real food table.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods.dart';

void main() {
  final names = {
    for (final r
        in (jsonDecode(
                  File('assets/data/food_database.json').readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>())
      r['id'] as String: r['name'] as String,
  };
  final catalog = {
    for (final e in kDietPlanCatalog) e.foodId: names[e.foodId]!,
  };
  Set<String> match(String name) => {
    for (final id in usualCatalogFoods(name, catalog)) catalog[id]!,
  };

  test('a name with a family is every catalog food of the family', () {
    for (final name in ['Chicken', 'grilled chicken breast with veg']) {
      expect(match(name), {
        'Chicken Breast (grilled)',
        'Chicken Curry',
        'Tandoori Chicken',
        'Chicken Tikka',
        'Chicken Drumstick (grilled)',
        'Chicken Thigh (grilled)',
      });
    }
    expect(match('Curd rice'), {'Curd (Dahi)', 'Hung Curd', 'Greek Yogurt'});
    expect(match('Milk'), {'Milk (Toned)', 'Milk (Full Cream)'});
  });

  test('a name without one never matches a food that has one', () {
    // The vegetable.
    expect(match('Drumstick (raw)'), isEmpty);
    expect(match('Butter'), {'Butter (Salted)'});
  });

  test('the same words win over a longer name', () {
    expect(match('Dosa'), {'Dosa (Plain)'});
    expect(match('White rice'), {'White Rice (cooked)'});
    expect(match('Rice'), {
      'White Rice (cooked)',
      'Brown Rice (cooked)',
      'Basmati Rice (cooked)',
      'Red Rice (cooked)',
      'Jeera Rice',
      'Lemon Rice',
    });
    expect(match('Paratha'), {
      'Aloo Paratha',
      'Gobi Paratha',
      'Mooli Paratha',
      'Methi Paratha',
    });
  });

  test('all its words and the same last one: no onion dosa for an onion', () {
    expect(match('Onion'), isEmpty);
    expect(match('Aloo'), isEmpty);
    expect(match('Aloo paratha'), {'Aloo Paratha'});
    // Every word counts, in any order but the last.
    expect(match('Masala aloo gobi'), isEmpty);
  });

  test('how it was cooked, served or spelled does not matter', () {
    for (final n in [
      'Roti',
      'chapati',
      'Chapathi',
      'whole wheat rotis',
      '2 small roti',
    ]) {
      expect(match(n), {'Roti (Whole Wheat)'}, reason: n);
    }
    for (final n in ['banana', '2 bananas', 'Banana x2', 'Banana (medium)']) {
      expect(match(n), {'Banana'}, reason: n);
    }
    expect(match('Dates'), {'Dates (Khajoor)'});
    // Nothing else, or nothing at all.
    expect(match('Plain bowl'), isEmpty);
    expect(match('123'), isEmpty);
    expect(match(''), isEmpty);
  });

  test('a longer name is not the food inside it', () {
    for (final n in [
      'Gulab Jamun',
      'Cashew Butter',
      'Mixed Nut Butter',
      'Maaza Mango',
      'Campa Cola Mango',
      'Tropicana Orange',
      'Minute Maid Pulpy Orange',
      'Maggi cheesy Tomato',
      'Balaji Chataka Pataka Tomato',
      'Brussels Sprouts (cooked)',
      'Butter roti',
      'Banana shake',
      'Veg biryani',
    ]) {
      expect(match(n), isEmpty, reason: n);
    }
  });

  test('names that only sound like a family have none; a second food in the '
      'name keeps its own', () {
    for (final (name, second) in [
      ('Chai (Milk Tea)', ('Paneer roll and milk tea', 'Paneer')),
      ('Cadbury Dairy Milk', ('Oats with dairy milk chocolate', 'Oats')),
      ('Milk Cake', ('Curd and milk cake', 'Curd')),
      ('Fish Oil Capsule', ('Chicken fried in fish oil', 'Chicken')),
      ('Soy Sauce', ('Chicken fried rice with soy sauce', 'Chicken')),
      ('Soya sauce', ('Tofu in soya sauce', 'Tofu')),
      ('Dal Moth', ('Egg with dal moth', 'Egg')),
    ]) {
      expect(foodFamilyOf(name).$2, isNull, reason: name);
      expect(match(name), isEmpty, reason: name);
      expect(foodFamilyOf(second.$1).$2, second.$2, reason: second.$1);
    }
    expect(foodFamilyOf('Cottage cheese'), (true, 'Paneer'));
    expect(match('Cottage Cheese'), contains('Paneer'));
    // The food itself still is one.
    expect(foodFamilyOf('Fish curry'), (true, 'Fish'));
    expect(foodFamilyOf('Soy milk'), (true, 'Soya'));
    expect(foodFamilyOf('Moong dal'), (true, 'Dal'));
    expect(foodFamilyOf('Cow milk'), (true, 'Milk'));
  });

  test('omelette and chaas: the words the log uses for egg and buttermilk', () {
    for (final n in ['Omelette', '2 omelets', 'masala omelette']) {
      expect(match(n), match('egg'), reason: n);
      expect(match(n), contains('Egg Omelette (Indian)'));
    }
    expect(match('paneer omelette'), match('paneer'));
    expect(match('Chaas'), {'Buttermilk (Chaas)'});
    expect(match('masala chaas'), isEmpty);
  });

  test('mixed vegetables, however they are written, are the mixed sabzi and '
      'curry; a dish made with them is not', () {
    for (final n in [
      'Mix Veg', 'Mixed vegetables', 'mixed veg sabzi', 'Mix vegetable', //
      'Mixed Sabzi (homemade)', 'Mixed veggies', 'veg mix', 'mixed sabji',
      'Mix Vegetable Subzi', 'Frozen mixed vegetables', 'Mixed Veg Curry',
    ]) {
      expect(match(n), {'Mixed Sabzi', 'Mixed Veg Curry'}, reason: n);
    }
    for (final n in [
      'Mixed Veg Soup', 'Mix veg pakora', 'Mixed veg paratha', //
      'Mixed veg fried rice', 'Mix veg momos', 'Mixed veg dosa', 'Mixed Nuts',
      'Mixed vegetable salad', 'Frozen vegetables', 'Mixed veg rice',
      'Mixed veg masala', 'Mix veg pulao',
    ]) {
      expect(match(n), isNot(contains('Mixed Sabzi')), reason: n);
      expect(match(n), isNot(contains('Mixed Veg Curry')), reason: n);
    }
    // Its other food, and the wider names, as before.
    expect(match('Mixed veg omelette'), match('omelette'));
    expect(match('Paneer mixed veg'), match('paneer'));
    expect(match('Veg curry'), {'Mixed Veg Curry'});
    expect(match('Mixed curry'), {'Mixed Veg Curry'});
    expect(match('Sabzi'), contains('Mixed Sabzi'));
  });

  test('every catalog food finds itself', () {
    for (final MapEntry(key: id, value: name) in catalog.entries) {
      expect(usualCatalogFoods(name, catalog), contains(id), reason: name);
    }
  });
}
