// test/contracts/server_diet_filter_parity_test.dart
//
// OI-599 (CLAUDE.md rule 25: the coach and the app use one rule): does a food
// row suit a food type, and which diet strategy caps a food's carbs. The app's
// rules are `searchPassesFoodType` (lib/features/nutrition/services/
// diet_plan_food_search.dart) and `kKetoItemCarbCap` through `planStrategyFor`
// (curated_diet_plan_generator.dart, diet_strategies.dart); the server ports
// are `passesFoodType` and `itemCarbCapFor`
// (supabase/functions/_shared/diet_filter.ts). Both read ONE fixture,
// supabase/functions/_shared/testdata/diet_filter_fixture.json (the Deno side:
// supabase/functions/_shared/diet_filter_test.ts).
//
// The fixture is WRITTEN from the app's code by this file (the app is the
// source): run with RECORD_DIET_FILTER_FIXTURE=1 to rewrite it. A normal run fails when
// the file differs from what the app's code gives today. The hand rows also
// carry their verdicts as literals below, so a wrong implementation cannot
// pin itself.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_food_search.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/diet_filter_fixture.json';
const _assetPath = 'assets/data/food_database.json';

/// The order of the four characters of a row's `pass` ('y' / 'n'). A
/// non-vegetarian passes every row, so it has no character.
const _passOrder = [
  FoodType.vegan,
  FoodType.veg,
  FoodType.eggetarian,
  FoodType.pescatarian,
];

/// The hand rows: (name, is_veg, is_vegan, the verdict the row MUST have).
/// `null` is a missing tag.
const List<(String, bool?, bool?, String)> _handRows = [
  // A whole-word fish word is not a prefix of another word.
  ('Basanti Pulao', false, false, 'nnnn'),
  ('Egg Basanti Pulao', false, false, 'nnyy'),
  // An egg word beside a meat word is meat.
  ('Egg Hot-dog', false, false, 'nnnn'),
  ('Egg Hamburger', false, false, 'nnnn'),
  ('Egg Chorizo Burrito', false, false, 'nnnn'),
  ('Egg Shawarma Wrap', false, false, 'nnnn'),
  // Fish names.
  ('Eel Fry', false, false, 'nnny'),
  ('Clam Chowder', false, false, 'nnny'),
  ('Fishcake', false, false, 'nnny'),
  ('Basa Fillet, Grilled', false, false, 'nnny'),
  // The meat of a sea animal is that animal.
  ('Crab-meat Salad', false, false, 'nnny'),
  ('Crabmeat Salad', false, false, 'nnny'),
  ('Crab Meat Salad', false, false, 'nnny'),
  ('Lobster Meat Roll', false, false, 'nnny'),
  // Bombay duck is a fish, also beside an egg word (the rewrite order).
  ('Bombay Duck Fry', false, false, 'nnny'),
  ('Bombay Duck Egg Curry', false, false, 'nnny'),
  // Egg and fish together is fish.
  ('Egg Fishcake', false, false, 'nnny'),
  ('Tuna Egg Salad', false, false, 'nnny'),
  // Meat.
  ('Goat Meat (cooked)', false, false, 'nnnn'),
  ('Egg and Meat Pie', false, false, 'nnnn'),
  ('Egg Duck Bowl', false, false, 'nnnn'),
  ('Duck Egg and Duck Curry', false, false, 'nnnn'),
  // Another bird's egg is an egg, everywhere it occurs (the phrase twice).
  ('Duck Egg and Quail Egg Salad', false, false, 'nnyy'),
  ('Mushroom Bhurji', false, false, 'nnyy'),
  ('Egg Curry', false, false, 'nnyy'),
  ('Anda Bhurji', false, false, 'nnyy'),
  ('Masala Omelette', false, false, 'nnyy'),
  // The coach's own name corpus (suggestMeal_test.ts), with the verdicts its
  // tests expect.
  ('Murgh Anda Curry', false, false, 'nnnn'),
  ('Chicken Egg Roll', false, false, 'nnnn'),
  ('Mutton Egg Biryani', false, false, 'nnnn'),
  ('Egg Keema Paratha', false, false, 'nnnn'),
  ('Egg Kheema Pav', false, false, 'nnnn'),
  ('Seekh Egg Roll', false, false, 'nnnn'),
  ('Egg Kabab', false, false, 'nnnn'),
  ('Egg Kebab Platter', false, false, 'nnnn'),
  ('Gosht Anda Curry', false, false, 'nnnn'),
  ('Bacon and Eggs', false, false, 'nnnn'),
  ('Ham and Egg Sandwich', false, false, 'nnnn'),
  ('Sausage Egg Muffin', false, false, 'nnnn'),
  ('Turkey Egg White Wrap', false, false, 'nnnn'),
  ('Beef and Egg Fried Rice', false, false, 'nnnn'),
  ('Pork Egg Roll', false, false, 'nnnn'),
  ('Salami Omelette', false, false, 'nnnn'),
  ('Pepperoni Omelette', false, false, 'nnnn'),
  ('Lamb and Fish Stew', false, false, 'nnnn'),
  ('Goat and Fish Curry', false, false, 'nnnn'),
  ('Tangdi Egg Masala', false, false, 'nnnn'),
  ('Nihari with Egg', false, false, 'nnnn'),
  ('Haleem with Egg', false, false, 'nnnn'),
  ('Rogan Egg Curry', false, false, 'nnnn'),
  ('Duck and Egg Noodles', false, false, 'nnnn'),
  ('Quail and Egg Salad', false, false, 'nnnn'),
  ('Veal Egg Schnitzel', false, false, 'nnnn'),
  ('Goose and Egg Pie', false, false, 'nnnn'),
  ('Ribs and Eggs', false, false, 'nnnn'),
  ('Lard Fried Egg', false, false, 'nnnn'),
  ('Surf and Turf (Beef, Prawn)', false, false, 'nnnn'),
  ('Egg and Prawn Fried Rice', false, false, 'nnny'),
  ('Egg Roll (Fish)', false, false, 'nnny'),
  ('Egg Sushi Roll', false, false, 'nnny'),
  ('Egg Hot Dog', false, false, 'nnnn'),
  ('Egg Hotdog', false, false, 'nnnn'),
  ('Egg McMuffin', false, false, 'nnnn'),
  ('Egg and Frankfurter', false, false, 'nnnn'),
  ('Egg Jerky Bowl', false, false, 'nnnn'),
  ('Sushi Roll (Salmon)', false, false, 'nnny'),
  // Upper case.
  ('TUNA EGG SALAD', false, false, 'nnny'),
  ('CHICKEN EGG ROLL', false, false, 'nnnn'),
  ('BOILED EGGS', false, false, 'nnyy'),
  // Tags. A missing tag this food type depends on hides the row.
  ('Plain Dal', true, true, 'yyyy'),
  ('Plain Dairy Dish', true, false, 'nyyy'),
  ('Untagged Veg Rice', null, true, 'nnnn'),
  ('Untagged Vegan Rice', true, null, 'nyyy'),
  ('Untagged Rice', null, null, 'nnnn'),
  ('Odd Tag Dish', false, true, 'ynnn'),
  // An exact-name list entry beats an opposite tag.
  ('Chicken Curry', true, true, 'nnnn'),
  ('Egg (Whole, boiled)', true, true, 'nnyy'),
  ('Fish Curry', true, true, 'nnny'),
  ('Dal Makhani', true, true, 'nyyy'),
  ('Paneer', true, true, 'nyyy'),
  ('Paneer Bhurji', true, true, 'nyyy'),
];

String _passOf(Map<String, dynamic> row) => [
      for (final t in _passOrder)
        searchPassesFoodType(row, t.storageKey) ? 'y' : 'n',
    ].join();

Map<String, dynamic> _row(String id, String name, Object? isVeg, Object? isVegan) =>
    {'id': id, 'name': name, 'is_veg': isVeg, 'is_vegan': isVegan};

num? _capFor(DietStrategy s, FoodType t) =>
    planStrategyFor(s, t) == DietStrategy.keto ? kKetoItemCarbCap : null;

Object? _plainNum(num? n) => n == null ? null : (n == n.roundToDouble() ? n.toInt() : n);

List<Map<String, dynamic>> _assetRows() =>
    (jsonDecode(File(_assetPath).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();

/// Every hand row in fixture order: the literal table, then every exact-name
/// list entry with the OPPOSITE tags (both true).
List<Map<String, dynamic>> _handFixtureRows() {
  final out = <Map<String, dynamic>>[];
  var i = 0;
  String nextId() => 'H${(++i).toString().padLeft(3, '0')}';
  for (final h in _handRows) {
    out.add(_row(nextId(), h.$1, h.$2, h.$3));
  }
  final listed = <String>{
    ...DietPlanGenerator.nonVegNamesForTest,
    ...DietPlanGenerator.dairyOrEggNamesForTest,
  }.toList()
    ..sort();
  for (final n in listed) {
    out.add(_row(nextId(), n, true, true));
  }
  return out;
}

/// The fixture text the app's code gives today. One row per line, so a
/// difference names one food.
String buildFixtureText() {
  final b = StringBuffer('{\n');
  b.writeln('"keto_item_carb_cap": ${jsonEncode(_plainNum(kKetoItemCarbCap))},');
  b.writeln('"pass_order": ${jsonEncode([for (final t in _passOrder) t.storageKey])},');
  b.writeln('"caps": [');
  final caps = <String>[
    for (final s in DietStrategy.values)
      for (final t in FoodType.values)
        jsonEncode({
          'strategy': s.storageKey,
          'food_type': t.storageKey,
          'cap': _plainNum(_capFor(s, t)),
        }),
  ];
  b.writeln(caps.join(',\n'));
  b.writeln('],');
  b.writeln('"patterns": ${jsonEncode({
        'egg': kSearchEggPattern,
        'fish': kSearchFishPattern,
        'meat': kSearchMeatPattern,
      })},');
  b.writeln('"rewrites": ${jsonEncode([
        for (final r in kSearchNameRewrites)
          {'pattern': r.pattern, 'replacement': r.replacement},
      ])},');
  b.writeln('"exact_names": ${jsonEncode({
        'non_veg': DietPlanGenerator.nonVegNamesForTest.toList()..sort(),
        'dairy_or_egg': DietPlanGenerator.dairyOrEggNamesForTest.toList()..sort(),
      })},');
  b.writeln('"rows": [');
  final rows = <String>[];
  for (final a in _assetRows()) {
    final r = _row(a['id'] as String, a['name'] as String, a['is_veg'], a['is_vegan']);
    // The verdict is taken on the WHOLE asset row (the search's input).
    rows.add(jsonEncode({...r, 'asset': true, 'pass': _passOf(a)}));
  }
  for (final r in _handFixtureRows()) {
    rows.add(jsonEncode({...r, 'asset': false, 'pass': _passOf(r)}));
  }
  b.writeln(rows.join(',\n'));
  b.writeln(']');
  b.writeln('}');
  return b.toString();
}

/// The first line where two texts differ, or null when they are equal.
String? fixtureDifference(String expected, String actual) {
  if (expected == actual) return null;
  final e = expected.split('\n');
  final a = actual.split('\n');
  for (var i = 0; i < e.length || i < a.length; i++) {
    final el = i < e.length ? e[i] : '<end>';
    final al = i < a.length ? a[i] : '<end>';
    if (el != al) return 'line ${i + 1}:\n  app:  $el\n  file: $al';
  }
  return 'texts differ';
}

void main() {
  test('the fixture is what the app\'s code gives (RECORD_DIET_FILTER_FIXTURE=1 rewrites it)', () {
    final expected = buildFixtureText();
    final file = File(_fixturePath);
    if (Platform.environment['RECORD_DIET_FILTER_FIXTURE'] == '1') {
      file.writeAsStringSync(expected);
    }
    expect(file.existsSync(), isTrue, reason: 'run with RECORD_DIET_FILTER_FIXTURE=1');
    expect(fixtureDifference(expected, file.readAsStringSync()), isNull);
  });

  test('the comparison is live: one changed character is a difference', () {
    final expected = buildFixtureText();
    expect(fixtureDifference(expected, expected), isNull);
    final at = expected.indexOf('"pass":"') + '"pass":"'.length;
    final flipped = expected.replaceRange(at, at + 1, expected[at] == 'y' ? 'n' : 'y');
    expect(fixtureDifference(expected, flipped), isNotNull);
    expect(fixtureDifference(expected, '$expected '), isNotNull);
  });

  test('the fixture parses and holds every asset row, the hand rows and both outcomes', () {
    final fx = jsonDecode(buildFixtureText()) as Map<String, dynamic>;
    final rows = (fx['rows'] as List).cast<Map<String, dynamic>>();
    final asset = _assetRows();
    expect(rows.where((r) => r['asset'] == true).length, asset.length);
    expect(asset.length, greaterThanOrEqualTo(1444));
    expect(rows.where((r) => r['asset'] == false).length, greaterThanOrEqualTo(_handRows.length + 20));
    for (var i = 0; i < 4; i++) {
      expect(rows.any((r) => (r['pass'] as String)[i] == 'y'), isTrue);
      expect(rows.any((r) => (r['pass'] as String)[i] == 'n'), isTrue);
    }
    expect((fx['caps'] as List).length, DietStrategy.values.length * FoodType.values.length);
    expect((fx['rewrites'] as List).length, 3);
  });

  group('hand rows have the verdict written here', () {
    for (final h in _handRows) {
      test('${h.$1} (is_veg ${h.$2}, is_vegan ${h.$3}) -> ${h.$4}', () {
        expect(_passOf(_row('H', h.$1, h.$2, h.$3)), h.$4);
      });
    }
  });

  test('a non-vegetarian passes every row, tagged or not', () {
    for (final h in _handRows) {
      expect(searchPassesFoodType(_row('H', h.$1, h.$2, h.$3), 'non_veg'), isTrue, reason: h.$1);
    }
  });

  test('the asset: how many rows each food type is offered', () {
    final counts = [0, 0, 0, 0];
    for (final a in _assetRows()) {
      final p = _passOf(a);
      for (var i = 0; i < 4; i++) {
        if (p[i] == 'y') counts[i]++;
      }
    }
    // vegan, veg, eggetarian, pescatarian. Vegan was 638 once the five tags
    // were corrected (Vada Pav, Pav Bhaji, Cold Coffee, Honey Chilli Potato,
    // Honey; OI-599), and is 630 since the eight doubtful tags were corrected
    // (OI-701, food library v13). The other three counts do not move: is_veg
    // stays true on all thirteen rows.
    expect(counts, [630, 1248, 1283, 1340]);
  });

  test('the five corrected rows are not vegan and stay vegetarian', () {
    final byId = {for (final a in _assetRows()) a['id']: a};
    for (final id in ['F0055', 'F0056', 'F0068', 'F0262', 'F0723']) {
      expect(byId[id]!['is_vegan'], isFalse, reason: id);
      expect(byId[id]!['is_veg'], isTrue, reason: id);
    }
  });

  test('the eight doubtful rows (OI-701, founder 2026-12-18) are not vegan and stay vegetarian', () {
    final byId = {for (final a in _assetRows()) a['id']: a};
    for (final id in ['F0591', 'F0779', 'F0780', 'F0781', 'F1063', 'F1189', 'F1222', 'F1364']) {
      expect(byId[id]!['is_vegan'], isFalse, reason: id);
      expect(byId[id]!['is_veg'], isTrue, reason: id);
      expect(_passOf(byId[id]!)[0], isNot('y'), reason: '$id must not reach a vegan');
    }
  });

  test('only a planned Keto strategy caps a food\'s carbs, at 6 g', () {
    expect(kKetoItemCarbCap, 6);
    for (final s in DietStrategy.values) {
      for (final t in FoodType.values) {
        final want = s == DietStrategy.keto && t != FoodType.vegan ? 6 : null;
        expect(_capFor(s, t), want, reason: '${s.storageKey} ${t.storageKey}');
      }
    }
  });

  test('the name rule: rewrites run before all three tests, everywhere', () {
    expect(searchNameFamily('Bombay Duck Fry'), DietFamily.fish);
    expect(searchNameFamily('Duck Egg and Quail Egg Salad'), DietFamily.egg);
    expect(searchNameFamily('Lobster Meat Roll'), DietFamily.fish);
    expect(searchNameFamily('Egg and Meat Pie'), isNull);
    expect(searchNameFamily('Fish and Egg Curry'), DietFamily.fish);
    expect(searchNameFamily('Paneer Tikka'), isNull);
  });
}
