// AS4b-3 (docs/plans/athlete-state-as4b3-protein-meal.md, D1 and D2): which
// meal the card names, what is remembered of the answers, and what the curated
// generator does with it, on the real food table.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog_rules.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/nutrition/services/protein_meal.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods_for_plan.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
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

const _today = '2027-02-01';

/// The protein of one day by meal; a meal that is absent was not eaten.
typedef _Eaten = Map<String, double>;

const _Eaten _shortDinner = {'breakfast': 25, 'lunch': 30, 'dinner': 12};

/// One day each, the last of them yesterday.
List<JudgedDay> _days(
  List<_Eaten> eaten, {
  double? target = 110,
  double kcal = 2000,
}) => judgeDays(
  [
    for (final (i, m) in eaten.indexed)
      NutritionDay(
        date: dayKeyOf(
          parseDayKey(_today)!.subtract(Duration(days: eaten.length - i)),
        ),
        logged: true,
        calories: kcal,
        protein: m.values.fold(0, (a, b) => a + b),
        proteinBySlot: m,
        mealSlots: m.keys.toSet(),
      ),
  ],
  (_) => target == null
      ? null
      : (calories: 2000, protein: target, carbs: 250, fat: 60, assumed: false),
  _today,
);

void main() {
  ({String slot, double averageG})? meal(
    List<JudgedDay> days, {
    int target = 110,
    Map<String, double> saved = const {},
  }) => shortMealToPlan(days, proteinTarget: target, savedProtein: saved);

  test('seven full days with a short dinner name it, with its average', () {
    expect(meal(_days(List.filled(6, _shortDinner))), isNull);
    expect(meal(_days(List.filled(7, _shortDinner))), (
      slot: 'dinner',
      averageG: 12.0,
    ));
    expect(
      meal(_days(List.filled(7, _shortDinner), kcal: 300)),
      isNull,
      reason: 'days with a meal or two are not full days',
    );
    expect(
      meal(
        _days([
          for (var i = 0; i < 7; i++) {..._shortDinner, 'breakfast': 6},
        ]),
      )?.slot,
      'breakfast',
    );
    expect(
      meal(
        _days([
          for (var i = 0; i < 7; i++)
            {'breakfast': 25, 'lunch': 10, 'dinner': 30},
        ]),
      )?.slot,
      'lunch',
    );
  });

  test('a day that is not a full one counts nowhere', () {
    final partial = _days(
      List.filled(3, {'breakfast': 1, 'lunch': 1, 'dinner': 40}),
      kcal: 300,
    );
    expect(meal([..._days(List.filled(6, _shortDinner)), ...partial]), isNull);
    expect(meal([..._days(List.filled(7, _shortDinner)), ...partial]), (
      slot: 'dinner',
      averageG: 12.0,
    ));
  });

  test('a meal must be eaten on half of the days, and be short when it is', () {
    const none = {'breakfast': 25.0, 'lunch': 35.0};
    List<_Eaten> mix(int evenings, double grams) => [
      for (var i = 0; i < 7; i++) {...none, if (i < evenings) 'dinner': grams},
    ];
    expect(meal(_days(mix(0, 0))), isNull);
    expect(meal(_days(mix(3, 12))), isNull);
    expect(meal(_days(mix(4, 12))), (slot: 'dinner', averageG: 12.0));
    expect(
      meal(_days([...mix(4, 12), none])),
      (slot: 'dinner', averageG: 12.0),
      reason: '4 of 8 days is half of them',
    );
    // Four good dinners of seven average 16 g a day, and are no short dinner.
    expect(meal(_days(mix(4, 28))), isNull);
  });

  test('60% of the share is short, a little more is not; only when the day is '
      'short too', () {
    // Dinner's share of 110 g is 27.5 g, 60% of it 16.5 g.
    _Eaten d(double dinner) => {'breakfast': 25, 'lunch': 30, 'dinner': dinner};
    expect(meal(_days(List.filled(7, d(16.5))))?.slot, 'dinner');
    expect(meal(_days(List.filled(7, d(16.6)))), isNull);
    // Lunch has 30%: 33 g, and 19.8 g of it.
    _Eaten l(double lunch) => {'breakfast': 25, 'lunch': lunch, 'dinner': 25};
    expect(meal(_days(List.filled(7, l(19.8))))?.slot, 'lunch');
    expect(meal(_days(List.filled(7, l(19.9)))), isNull);
    // 112 g on a target of 110 g: the day is fine.
    const fine = {'breakfast': 40.0, 'lunch': 60.0, 'dinner': 12.0};
    expect(meal(_days(List.filled(7, fine))), isNull);
    // The share is that of the target the plan is built with.
    expect(meal(_days(List.filled(7, d(16.6))), target: 112)?.slot, 'dinner');
    expect(meal(_days(List.filled(7, d(12))), target: 0), isNull);
    expect(meal(_days(List.filled(7, d(12)), target: null)), isNull);
  });

  test('a saved plan with enough protein there is the answer already', () {
    final days = _days(List.filled(7, _shortDinner));
    // 90% of 27.5 g.
    expect(meal(days, saved: {'dinner': 24.75}), isNull);
    expect(meal(days, saved: {'dinner': 24.7})?.slot, 'dinner');
    expect(meal(days, saved: {'lunch': 60})?.slot, 'dinner');
  });

  test('the days are the 28 before today, and today', () {
    final days = _days(List.filled(40, _shortDinner));
    final recent = recentDays([
      ...days,
      ...judgeDays([const NutritionDay(date: _today)], (_) => null, _today),
    ], _today);
    expect(recent, hasLength(29));
    expect((recent.first.date, recent.last.date), ('2027-01-04', _today));
    expect(recentDays(days, 'no day'), isEmpty);
    // Breakfast was the short one before; now it is dinner.
    final changed = _days([
      ...List.filled(60, {'breakfast': 2, 'lunch': 30, 'dinner': 25}),
      ...List.filled(28, _shortDinner),
    ]);
    expect(proteinShortFact(changed).meal!.slot, 'breakfast');
    expect(meal(recentDays(changed, _today))?.slot, 'dinner');
  });

  test('the memory: the last accepted meal, until something else is answered '
      'under its key', () {
    const yes = ProposalDecisionKind.accepted,
        no = ProposalDecisionKind.notNow,
        stop = ProposalDecisionKind.stop,
        resume = ProposalDecisionKind.resume,
        much = ProposalDecisionKind.tooMuch;
    String? on(
      List<(String, ProposalDecisionKind)> log, [
      ProposalCode code = ProposalCode.n3,
    ]) => proteinMealOn([
      for (final (i, (key, kind)) in log.indexed)
        ProposalDecision(
          code: code,
          key: key,
          kind: kind,
          day: _today,
          seq: i + 1,
        ),
    ]);
    const d = 'n3:dinner', b = 'n3:breakfast';
    expect(proteinMealKey('dinner'), d);
    expect(on([]), isNull);
    expect(on([(d, yes)]), 'dinner');
    expect(on([('n3:lunch', yes)]), 'lunch');
    expect(on([(d, yes)], ProposalCode.n4), isNull);
    for (final off in [no, much, stop, resume]) {
      expect(on([(d, yes), (d, off)]), isNull, reason: '$off');
      expect(on([(d, yes), (b, off)]), 'dinner', reason: 'another meal: $off');
    }
    expect(on([(d, no), (d, yes)]), 'dinner');
    expect(on([(d, yes), (b, yes)]), 'breakfast');
    expect(on([(d, yes), (b, yes), (d, no)]), 'breakfast');
    expect(on([(d, yes), (b, yes), (b, no)]), isNull, reason: 'not dinner');
    expect(on([(d, yes), (d, no), (d, resume)]), isNull);
    for (final junk in ['n3', 'n3:', 'n3:evening', 'dinner', 'n4']) {
      expect(on([(junk, yes)]), isNull, reason: junk);
      expect(on([(d, yes), (junk, yes)]), isNull, reason: 'then $junk');
    }
  });

  group('the generator', () {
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
    const low = (DietStrategy.lowCarb, 100.0), keto = (DietStrategy.keto, 30.0);
    const balanced = (DietStrategy.balanced, null);
    List<DietMealPlan> plan(
      FoodType type,
      int kcal,
      int protein,
      (DietStrategy, double?) s, {
      String? meal,
      Set<String> usual = const {},
      int seed = 3,
    }) => generator.generate(
      DietPlanInputs(
        calorieTarget: kcal,
        proteinTarget: protein,
        dietPreference: type.storageKey,
        seed: seed,
        strategy: s.$1,
        carbTarget: s.$2,
        usualFoods: usual,
        proteinMeal: meal,
      ),
    );
    String sig(List<DietMealPlan> day) => [
      for (final m in day)
        for (final i in m.items) '${m.slotKey}:${i.foodId}@${i.servingG}',
    ].join(' ');

    /// How many of 20 plans have the meal at its share, and the lowest.
    (int, int) atShare(
      FoodType type,
      int kcal,
      int protein,
      (DietStrategy, double?) s,
      String slot,
      String? meal,
    ) {
      var hits = 0, lowest = 999;
      for (var i = 0; i < 20; i++) {
        final day = plan(
          type,
          kcal,
          protein,
          s,
          meal: meal,
          seed: 20270000 + i * 7919,
        );
        final m = day.firstWhere((m) => m.slotKey == slot);
        if (m.totalProtein >= m.targetProtein * 0.95) hits++;
        lowest = min(lowest, m.totalProtein);
        final families = <DietFamily, int>{};
        for (final f in day.expand((m) => m.items)) {
          final family = dietCatalogFamily(f.foodId)!;
          families[family] = (families[family] ?? 0) + 1;
        }
        for (final MapEntry(key: family, value: n) in families.entries) {
          final cap = dietFamilyCapFor(family, s.$1, foodType: type);
          expect(n, lessThanOrEqualTo(cap ?? 99), reason: '$family');
        }
      }
      return (hits, lowest);
    }

    test('the meal gets its share, as measured', () {
      const rows = [
        (FoodType.veg, 2000, 110, balanced, 'dinner'),
        (FoodType.veg, 1500, 110, balanced, 'dinner'),
        (FoodType.vegan, 1800, 110, balanced, 'lunch'),
        (FoodType.nonVeg, 2000, 130, balanced, 'breakfast'),
        (FoodType.nonVeg, 2000, 130, keto, 'breakfast'),
        (FoodType.eggetarian, 2000, 130, low, 'breakfast'),
      ];
      expect(
        [
          for (final (type, kcal, protein, s, slot) in rows)
            (
              atShare(type, kcal, protein, s, slot, null),
              atShare(type, kcal, protein, s, slot, slot),
            ),
        ],
        // (plans at the share, lowest grams): today, then with the rule.
        const [
          ((11, 23), (20, 27)),
          ((0, 14), (15, 25)),
          ((5, 23), (19, 31)),
          ((9, 19), (20, 33)),
          ((5, 21), (18, 30)),
          ((7, 21), (14, 28)),
        ],
      );
    });

    test('the plans, as built on the day of the rule', () {
      // Holds what the counts above are too coarse for. A change to the food
      // table, the catalog or the rule moves it: look at the measure, then
      // record it again.
      final all = [
        for (final type in FoodType.values)
          for (final s in [balanced, low, keto])
            for (final meal in kProteinMeals)
              sig(plan(type, 2000, 120, s, meal: meal)),
      ];
      expect(
        sha1.convert(utf8.encode(all.join('|'))).toString(),
        'edb471398e65c2195f78eadbb080b3c18d8dc411',
      );
    });

    test('without a meal, or with a slot no day has, every plan is the one of '
        'today', () {
      for (final type in [FoodType.veg, FoodType.nonVeg]) {
        for (final s in [balanced, low, keto]) {
          final today = sig(plan(type, 2000, 110, s));
          expect(sig(plan(type, 2000, 110, s, meal: 'supper')), today);
          expect(sig(plan(type, 2000, 110, s, meal: '')), today);
        }
      }
      expect(
        sig(plan(FoodType.veg, 2000, 110, balanced, meal: 'dinner')),
        isNot(sig(plan(FoodType.veg, 2000, 110, balanced))),
      );
    });

    test('a target of 0 still builds a curated plan', () {
      generator.lastFallbackCount = 0;
      expect(plan(FoodType.veg, 2000, 0, balanced, meal: 'dinner'), isNotEmpty);
      expect(generator.lastFallbackCount, 0);
    });

    test('Keto for a vegan and Low carb without a carb target, both built as '
        'Balanced, keep the meal', () {
      final want = sig(
        plan(FoodType.vegan, 1800, 110, balanced, meal: 'lunch'),
      );
      expect(want, isNot(sig(plan(FoodType.vegan, 1800, 110, balanced))));
      expect(sig(plan(FoodType.vegan, 1800, 110, keto, meal: 'lunch')), want);
      expect(
        sig(
          plan(FoodType.vegan, 1800, 110, (
            DietStrategy.lowCarb,
            null,
          ), meal: 'lunch'),
        ),
        want,
      );
    });

    test('beside the usual foods both count', () {
      // Rice, dal, roti, paneer and curd dishes: any five of the catalog do.
      final usual = {
        for (final day in [plan(FoodType.veg, 2000, 110, balanced, seed: 5)])
          for (final f in day.expand((m) => m.items).take(5)) f.foodId,
      };
      var hits = 0, items = 0, eaten = 0, before = 0, all = 0;
      for (var i = 0; i < 20; i++) {
        final both = plan(
          FoodType.veg,
          2000,
          110,
          balanced,
          meal: 'dinner',
          usual: usual,
          seed: 20270000 + i * 7919,
        );
        final m = both.firstWhere((m) => m.slotKey == 'dinner');
        if (m.totalProtein >= m.targetProtein * 0.95) hits++;
        final f = both.expand((m) => m.items);
        items += f.length;
        eaten += f.where((x) => usual.contains(x.foodId)).length;
        final plain = plan(
          FoodType.veg,
          2000,
          110,
          balanced,
          meal: 'dinner',
          seed: 20270000 + i * 7919,
        ).expand((m) => m.items);
        all += plain.length;
        before += plain.where((x) => usual.contains(x.foodId)).length;
      }
      expect(hits, greaterThanOrEqualTo(18));
      expect(eaten / items, greaterThan(1.5 * before / all));
    });
  });
}
