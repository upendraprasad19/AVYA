// AS4b-2 (docs/plans/athlete-state-as4b2-usual-foods.md, D2 and D4): what the
// curated generator does with the user's usual foods, on the real food table,
// for the made-up users the rule was measured on.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog_rules.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

class _Repo implements FoodRepository {
  _Repo(this._byId);
  final Map<String, Map<String, dynamic>> _byId;
  @override
  Map<String, dynamic>? getById(String id) => _byId[id];
  @override
  List<Map<String, dynamic>> getAll() => _byId.values.toList();
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _User = ({FoodType type, int kcal, int protein, List<String> foods});

const Map<String, _User> _users = {
  'heavy logger': (
    type: FoodType.nonVeg,
    kcal: 2000,
    protein: 144,
    foods: [
      'curd', 'whey protein', 'eggs', 'ghee', 'almonds', 'onion', 'salad', //
      'mixed vegetables', 'rice', 'dates', 'paneer', 'cashews', 'coffee',
      'egg whites', 'spinach', 'cooked chicken breast', 'milk', 'oats',
      'peanut butter', 'roti', 'tomato', 'walnuts',
    ],
  ),
  'its top 8': (
    type: FoodType.nonVeg,
    kcal: 2000,
    protein: 144,
    foods: [
      'curd', 'whey protein', 'eggs', 'ghee', 'almonds', 'salad', 'rice', //
      'roti',
    ],
  ),
  'south veg': (
    type: FoodType.veg,
    kcal: 2000,
    protein: 120,
    foods: [
      'idli', 'dosa', 'sambar', 'rice', 'curd', 'banana', 'coffee', 'dal', //
      'poha',
    ],
  ),
  'three staples': (
    type: FoodType.nonVeg,
    kcal: 2200,
    protein: 130,
    foods: ['rice', 'dal', 'roti'],
  ),
  'breakfast only': (
    type: FoodType.nonVeg,
    kcal: 2200,
    protein: 130,
    foods: ['eggs', 'milk', 'banana'],
  ),
  'vegan': (
    type: FoodType.vegan,
    kcal: 1800,
    protein: 110,
    foods: [
      'roti', 'dal', 'rice', 'bhindi', 'banana', 'peanuts', 'soya chunks', //
    ],
  ),
  'five foods': (
    type: FoodType.nonVeg,
    kcal: 2000,
    protein: 130,
    foods: ['eggs', 'rice', 'roti', 'curd', 'chicken'],
  ),
  'four foods': (
    type: FoodType.veg,
    kcal: 2000,
    protein: 110,
    foods: ['dal', 'rice', 'curd', 'banana'],
  ),
  'eggs rice curd': (
    type: FoodType.nonVeg,
    kcal: 2000,
    protein: 130,
    foods: ['eggs', 'rice', 'curd'],
  ),
  'chicken rice': (
    type: FoodType.nonVeg,
    kcal: 2400,
    protein: 150,
    foods: ['chicken', 'rice', 'eggs', 'banana', 'oats'],
  ),
  'roti sabzi': (
    type: FoodType.veg,
    kcal: 2000,
    protein: 110,
    foods: ['roti', 'aloo gobi', 'bhindi masala', 'curd', 'milk'],
  ),
  'paneer dal': (
    type: FoodType.veg,
    kcal: 2000,
    protein: 130,
    foods: ['paneer', 'dal', 'roti', 'apple'],
  ),
  'poha tea': (
    type: FoodType.veg,
    kcal: 1800,
    protein: 90,
    foods: ['poha', 'tea', 'biscuit', 'rice', 'dal', 'papad'],
  ),
  'eggetarian': (
    type: FoodType.eggetarian,
    kcal: 2000,
    protein: 130,
    foods: ['eggs', 'roti', 'dal', 'curd', 'banana'],
  ),
  'pescatarian': (
    type: FoodType.pescatarian,
    kcal: 2000,
    protein: 130,
    foods: ['fish curry', 'rice', 'dal', 'curd', 'papaya'],
  ),
  'low carb eater': (
    type: FoodType.nonVeg,
    kcal: 1800,
    protein: 140,
    foods: [
      'eggs', 'chicken', 'paneer', 'ghee', 'almonds', 'spinach', 'cucumber', //
    ],
  ),
  'snacker': (
    type: FoodType.nonVeg,
    kcal: 2000,
    protein: 130,
    foods: ['almonds', 'dates', 'banana', 'apple', 'coffee'],
  ),
  'cut female veg': (
    type: FoodType.veg,
    kcal: 1500,
    protein: 110,
    foods: [
      'roti', 'dal', 'paneer', 'curd', 'apple', 'chai', 'poha', 'aloo gobi', //
    ],
  ),
};

/// The required places the foods fill: Balanced (of 11), Low carb (8), Keto (7).
const Map<String, (int, int, int)> _places = {
  'heavy logger': (10, 8, 6),
  'its top 8': (5, 4, 3),
  'south veg': (7, 4, 1),
  'three staples': (5, 3, 0),
  'breakfast only': (2, 1, 1),
  'five foods': (5, 4, 3),
  'four foods': (7, 4, 1),
  'eggs rice curd': (4, 3, 2),
  'chicken rice': (6, 3, 2),
  'roti sabzi': (4, 4, 1),
  'paneer dal': (5, 5, 2),
  'poha tea': (5, 3, 0),
  'eggetarian': (7, 5, 3),
  'pescatarian': (7, 4, 3),
  'low carb eater': (5, 6, 6),
  'snacker': (2, 2, 1),
  'cut female veg': (7, 6, 3),
};

const _strategies = [
  (DietStrategy.balanced, null),
  (DietStrategy.lowCarb, 100.0),
  (DietStrategy.keto, 30.0),
];

typedef _Days = ({
  double share,
  double meanProtein,
  double minKcal,
  double maxKcal,
  int foods,
});

void main() {
  final byId = {
    for (final r
        in (jsonDecode(
                  File('assets/data/food_database.json').readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>())
      r['id'] as String: r,
  };
  final generator = CuratedDietPlanGenerator.forTest(_Repo(byId));
  final catalog = {
    for (final e in kDietPlanCatalog) e.foodId: byId[e.foodId]!['name'] as String,
  };
  Set<String> idsOf(Iterable<String> foods) => {
    for (final f in foods) ...usualCatalogFoods(f, catalog),
  };
  DietPlanInputs inputs(
    _User u,
    (DietStrategy, double?) s, {
    int seed = 3,
    Set<String> usual = const {},
  }) => DietPlanInputs(
    calorieTarget: u.kcal,
    proteinTarget: u.protein,
    dietPreference: u.type.storageKey,
    seed: seed,
    strategy: s.$1,
    carbTarget: s.$2,
    usualFoods: usual,
  );
  int places(_User u, (DietStrategy, double?) s, Set<String> ids) =>
      generator.usualPlaces(
        foodType: u.type,
        strategy: s.$1,
        carbTarget: s.$2,
        usualFoods: ids,
      );
  List<String> sig(List<DietMealPlan> day) => [
    for (final m in day)
      for (final i in m.items) '${m.slotKey}:${i.foodId}@${i.servingG}',
  ];

  test('the places the usual foods fill, as measured', () {
    for (final MapEntry(key: name, value: want) in _places.entries) {
      final u = _users[name]!, ids = idsOf(u.foods);
      expect(
        (
          places(u, _strategies[0], ids),
          places(u, _strategies[1], ids),
          places(u, _strategies[2], ids),
        ),
        want,
        reason: name,
      );
    }
    // Keto is built as Balanced for a vegan, and Low carb without a target.
    final v = _users['vegan']!, ids = idsOf(v.foods);
    expect(places(v, _strategies[0], ids), 8);
    expect(places(v, _strategies[1], ids), 6);
    expect(places(v, _strategies[2], ids), 8);
    expect(places(v, (DietStrategy.lowCarb, null), ids), 8);
    expect(places(v, _strategies[0], const {}), 0);
  });

  test('a cap and a shared ingredient limit the places', () {
    final u = _users['five foods']!;
    // Eight egg dishes, and a day holds one (two for an eggetarian).
    final eggs = idsOf(['eggs']);
    expect(eggs.length, greaterThan(4));
    expect(places(u, _strategies[0], eggs), 1);
    expect(places(_users['eggetarian']!, _strategies[0], eggs), 2);
    // Paneer paratha with paneer bhurji is one breakfast place, with egg two.
    final id = {for (final e in catalog.entries) e.value: e.key};
    int breakfast(String protein) {
      final ids = {id['Paneer Paratha']!, id[protein]!};
      return CuratedDietPlanGenerator.forTest(
        _Repo(byId),
        catalog: [
          for (final e in kDietPlanCatalog)
            if (ids.contains(e.foodId))
              CatalogEntry(e.foodId, [
                e.roles.firstWhere((r) => r.name.startsWith('breakfast')),
              ], e.family, e.portions),
        ],
      ).usualPlaces(
        foodType: FoodType.nonVeg,
        strategy: DietStrategy.balanced,
        carbTarget: null,
        usualFoods: ids,
      );
    }

    expect(breakfast('Paneer Bhurji'), 1);
    expect(breakfast('Egg Bhurji'), 2);
  });

  test('without a usual food in the pool every plan is the one of today', () {
    final u = _users['four foods']!; // vegetarian
    for (final s in _strategies) {
      for (final usual in [
        {'F9999'},
        idsOf(['chicken']),
      ]) {
        expect(
          sig(generator.generate(inputs(u, s, usual: usual))),
          sig(generator.generate(inputs(u, s))),
          reason: '${s.$1} $usual',
        );
      }
    }
    expect(
      sig(generator.generate(inputs(u, _strategies[0], usual: idsOf(u.foods)))),
      isNot(sig(generator.generate(inputs(u, _strategies[0])))),
    );
  });

  test('the same seed gives the same plan; a vegan on Keto keeps the foods', () {
    final u = _users['vegan']!, ids = idsOf(u.foods);
    final keto = sig(
      generator.generate(inputs(u, _strategies[2], usual: ids)),
    );
    expect(
      keto,
      sig(generator.generate(inputs(u, _strategies[2], usual: ids))),
    );
    // Built as Balanced, with the same foods and the same draws.
    expect(
      keto,
      sig(generator.generate(inputs(u, _strategies[0], usual: ids))),
    );
    expect(
      keto,
      isNot(sig(generator.generate(inputs(u, _strategies[2])))),
    );
  });

  test('the plans of the made-up users, as built on the day of the rule', () {
    // Holds what the bands below are too wide for, such as counting only the
    // foods with a portion. A change to the food table, the catalog or the
    // rule moves it: look at the measure, then record it again.
    final all = [
      for (final u in _users.values)
        for (final s in _strategies)
          sig(generator.generate(inputs(u, s, usual: idsOf(u.foods)))).join(),
    ];
    expect(sha1.convert(utf8.encode(all.join('|'))).toString(), '58e03eb0daa0e661ebef59f9198887a59c7abd1e');
  });

  test('from four places on: more usual foods, the targets as today, the caps '
      'and the food type kept', () {
    const seeds = 10;
    generator.lastFallbackCount = 0;
    _Days days(_User u, (DietStrategy, double?) s, Set<String> ids, bool on) {
      var items = 0, usual = 0, protein = 0.0, lo = 9.0, hi = 0.0;
      final seen = <String>{};
      for (var i = 0; i < seeds; i++) {
        final day = generator.generate(
          inputs(u, s, seed: i * 7919 + 3, usual: on ? ids : const {}),
        );
        final all = [for (final m in day) ...m.items];
        items += all.length;
        usual += all.where((f) => ids.contains(f.foodId)).length;
        seen.addAll(all.map((f) => f.foodId));
        protein += all.fold(0, (a, f) => a + f.protein) / u.protein;
        final k = all.fold(0, (a, f) => a + f.calories) / u.kcal;
        lo = min(lo, k);
        hi = max(hi, k);
        expect(all.map((f) => f.foodId).toSet(), hasLength(all.length));
        final families = <DietFamily, int>{};
        for (final f in all) {
          expect(
            DietPlanGenerator.passesDiet(
              byId[f.foodId]!,
              u.type.storageKey,
              family: dietCatalogFamily(f.foodId),
            ),
            isTrue,
            reason: f.name,
          );
          final family = dietCatalogFamily(f.foodId)!;
          families[family] = (families[family] ?? 0) + 1;
        }
        for (final MapEntry(key: family, value: n) in families.entries) {
          final cap = dietFamilyCapFor(family, s.$1, foodType: u.type);
          expect(n, lessThanOrEqualTo(cap ?? 99), reason: '$family');
        }
      }
      return (
        share: usual / items,
        meanProtein: protein / seeds,
        minKcal: lo,
        maxKcal: hi,
        foods: seen.length,
      );
    }

    final ratios = <double>[];
    for (final MapEntry(key: name, value: u) in _users.entries) {
      final ids = idsOf(u.foods);
      for (final s in _strategies) {
        if (u.type == FoodType.vegan && s.$1 == DietStrategy.keto) continue;
        if (places(u, s, ids) < 4) continue;
        final before = days(u, s, ids, false), now = days(u, s, ids, true);
        final why = '$name ${s.$1.name}';
        ratios.add(now.share / before.share);
        // Measured over these seeds: 1.19 at least, protein 0.035 of the
        // target lower at most. The mean below holds the rule's strength.
        expect(ratios.last, greaterThan(1.1), reason: why);
        expect(now.meanProtein, greaterThan(before.meanProtein - 0.06),
            reason: why);
        expect(now.minKcal, greaterThan(before.minKcal - 0.06), reason: why);
        expect(now.maxKcal, lessThan(1.12), reason: why);
        expect(now.foods, greaterThan(20), reason: '$why: still a variety');
      }
    }
    expect(ratios, hasLength(30));
    expect(ratios.reduce((a, b) => a + b) / 30, greaterThan(2)); // 2.27
    expect(generator.lastFallbackCount, 0);
  });
}
