// lib/features/nutrition/services/curated_diet_plan_generator.dart
//
// Curated, template-based diet plan generator (diet plan Unit 1, 2026-11-14,
// docs/plans/diet-food-quality.md §3.2; closes OI-214, recurrence of d3c7a9).
//
// Why it exists: the legacy anchor-protein generator (diet_plan_generator.dart)
// drew fillers from WHOLE database categories, so plans carried Brie, kimchi,
// Thums Up, jam, three soy rows a day and two staples per meal. This one only
// picks from the hand-curated catalog (diet_plan_catalog.dart) and fills a
// fixed meal template per slot:
//
//   Breakfast         breakfastMain + breakfastProtein   (+ fruit)
//   Mid-Morning Snack fruit                              (+ snack)
//   Lunch             mainProtein + grain + sabzi + side
//   Evening Snack     snack                              (+ fruit)
//   Dinner            mainProtein + grain + sabzi        (+ side)
//
// Algorithm (deterministic for a seed):
//   1. sample a day: per slot and role, a uniform pick among catalog entries
//      that pass the diet preference, are not used yet today, keep their
//      family under its daily cap and share no key-ingredient word with the
//      meal's other items;
//   2. size each slot: try every combination of the entries' allowed portions
//      (an optional item may be 0) and keep the best slot score;
//   3. keep the best of [_samples] sampled days (a food type with slot needs
//      samples [_needSampleFactor] times as many) by the day score (calories,
//      protein band, and a fiber floor at 70 % of the profile target);
//   4. if no sample is valid, fall back to the legacy generator.
//
// Runtime reads: the catalog + FoodRepository rows + passesDiet ONLY. It never
// filters on is_ultra_processed / is_everyday, so a device whose v4 food
// re-seed failed (a v3 box) still generates; catalog ids missing from the box
// are skipped.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import 'diet_plan_catalog.dart';
import 'diet_plan_catalog_rules.dart';
import 'diet_plan_generator.dart';
import 'diet_plan_slot_needs.dart';

/// Template of one meal slot.
class CuratedSlotTemplate {
  final String name;
  final String slotKey;
  final double share; // of the daily calorie AND protein target
  final List<DietRole> required;
  final List<DietRole> optional;
  const CuratedSlotTemplate(
    this.name,
    this.slotKey,
    this.share,
    this.required,
    this.optional,
  );

  /// Every role this slot can hold, required first (item order in the plan).
  List<DietRole> get roles => [...required, ...optional];
}

/// The five slots — names, keys and shares identical to the legacy generator
/// (diet_plan_generator.dart `_slotDefs`), so the saved plan and every reader
/// keep working unchanged.
const List<CuratedSlotTemplate> kCuratedSlotTemplates = [
  CuratedSlotTemplate(
    'Breakfast',
    'breakfast',
    0.25,
    [DietRole.breakfastMain, DietRole.breakfastProtein],
    [DietRole.fruit],
  ),
  CuratedSlotTemplate(
    'Mid-Morning Snack',
    'mid_morning',
    0.10,
    [DietRole.fruit],
    [DietRole.snack],
  ),
  CuratedSlotTemplate('Lunch', 'lunch', 0.30, [
    DietRole.mainProtein,
    DietRole.grain,
    DietRole.sabzi,
    DietRole.side,
  ], []),
  CuratedSlotTemplate(
    'Evening Snack',
    'evening',
    0.10,
    [DietRole.snack],
    [DietRole.fruit],
  ),
  CuratedSlotTemplate(
    'Dinner',
    'dinner',
    0.25,
    [DietRole.mainProtein, DietRole.grain, DietRole.sabzi],
    [DietRole.side],
  ),
];

/// Unit 3b (docs/plans/diet-strategy-3b.md): Keto has no grain, no fruit and
/// no breakfast grain; a fat (ghee, butter, coconut) is optional at the three
/// main meals. Same names, keys and shares as Balanced.
const List<CuratedSlotTemplate> kKetoSlotTemplates = [
  CuratedSlotTemplate('Breakfast', 'breakfast', 0.25,
      [DietRole.breakfastProtein], [DietRole.snack, DietRole.fat]),
  CuratedSlotTemplate('Mid-Morning Snack', 'mid_morning', 0.10,
      [DietRole.snack], []),
  CuratedSlotTemplate('Lunch', 'lunch', 0.30,
      [DietRole.mainProtein, DietRole.sabzi], [DietRole.side, DietRole.fat]),
  CuratedSlotTemplate('Evening Snack', 'evening', 0.10, [DietRole.snack], []),
  CuratedSlotTemplate('Dinner', 'dinner', 0.25,
      [DietRole.mainProtein, DietRole.sabzi], [DietRole.side, DietRole.fat]),
];

/// Unit 3b: Low carb keeps one grain at lunch, none at dinner; breakfast is a
/// protein with an optional breakfast main; an optional fat at all but mid-morning.
const List<CuratedSlotTemplate> kLowCarbSlotTemplates = [
  CuratedSlotTemplate('Breakfast', 'breakfast', 0.25,
      [DietRole.breakfastProtein], [DietRole.breakfastMain, DietRole.fat]),
  CuratedSlotTemplate('Mid-Morning Snack', 'mid_morning', 0.10,
      [DietRole.snack], [DietRole.fruit]),
  CuratedSlotTemplate('Lunch', 'lunch', 0.30, [
    DietRole.mainProtein,
    DietRole.grain,
    DietRole.sabzi,
  ], [DietRole.side, DietRole.fat]),
  CuratedSlotTemplate('Evening Snack', 'evening', 0.10, [DietRole.snack], [DietRole.fat]),
  CuratedSlotTemplate('Dinner', 'dinner', 0.25,
      [DietRole.mainProtein, DietRole.sabzi], [DietRole.side, DietRole.fat]),
];

/// The slot templates for [strategy].
List<CuratedSlotTemplate> curatedTemplatesFor(DietStrategy strategy) =>
    switch (strategy) {
      DietStrategy.balanced => kCuratedSlotTemplates,
      DietStrategy.lowCarb => kLowCarbSlotTemplates,
      DietStrategy.keto => kKetoSlotTemplates,
    };

/// Keto: the most carbs (g) one item may carry at its smallest portion.
const double kKetoItemCarbCap = 6;

/// Template for a slot key, or null.
CuratedSlotTemplate? curatedTemplateForSlot(
  String slotKey, {
  DietStrategy strategy = DietStrategy.balanced,
}) {
  for (final t in curatedTemplatesFor(strategy)) {
    if (t.slotKey == slotKey) return t;
  }
  return null;
}

/// The key-ingredient words of a food name (see [dietCoherenceTokens]).
Set<String> coherenceTokensOf(String name) => RegExp(r'[a-z]+')
    .allMatches(name.toLowerCase())
    .map((m) => m.group(0)!)
    .where(dietCoherenceTokens.contains)
    .toSet();

/// A catalog entry joined with its food row.
class CuratedCandidate {
  final CatalogEntry entry;
  final Map<String, dynamic> row;
  final int catalogIndex;
  CuratedCandidate(this.entry, this.row, this.catalogIndex);

  String get id => entry.foodId;
  String get name => row['name'] as String? ?? entry.foodId;
  double get kcal => _num(row['calories_std']);
  double get protein => _num(row['protein_std']);
  double get carbs => _num(row['carbs_std']);
  double get fat => _num(row['fat_std']);
  double get servingG => _num(row['standard_serving_g'], fallback: 100);
  double get fiberPer100 => _num(row['fiber_per_100g']);
  double get fiber => fiberPer100 * servingG / 100;
  String get servingDesc =>
      row['standard_serving_desc'] as String? ?? '1 serving';
  String get category => row['category'] as String? ?? '';
  Set<String> get tokens => coherenceTokensOf(name);

  static double _num(Object? v, {double fallback = 0}) =>
      v is num ? v.toDouble() : fallback;

  /// The plan item for this food at portion [m] in [role].
  DietPlanFoodItem toItem(double m, DietRole role) {
    final g = servingG * m;
    return DietPlanFoodItem(
      foodId: id,
      name: name,
      servingDesc: scaleServingDesc(servingDesc, m),
      servingG: g,
      calories: (kcal * m).round(),
      protein: (protein * m).round(),
      carbs: (carbs * m).round(),
      fat: (fat * m).round(),
      fiber: (fiberPer100 * g / 100).round(),
      category: category,
      isAnchor:
          role == DietRole.breakfastProtein || role == DietRole.mainProtein,
      role: role.name,
    );
  }
}

class _Pick {
  final CuratedCandidate cand;
  final DietRole role;
  final bool optional;
  _Pick(this.cand, this.role, this.optional);
}

class _SizedSlot {
  final CuratedSlotTemplate template;
  final List<_Pick> picks;
  final List<double> mults; // 0 = optional item dropped
  final double kcal;
  final double protein;
  final double fiber;
  final double carbs;
  _SizedSlot(this.template, this.picks, this.mults, this.kcal, this.protein,
      this.fiber, this.carbs);
}

/// What still fits into one day: its role, no food twice, the family's cap for
/// the day, no key ingredient twice in a meal.
class _DayPicks {
  _DayPicks(this._strategy, this._foodType);

  final DietStrategy _strategy;
  // Eggetarian and pescatarian days hold 2 egg / fish items
  // (dietFamilyFoodTypeCapOverride).
  final FoodType _foodType;
  final _used = <String>{};
  final _familyCount = <DietFamily, int>{};
  final _mealTokens = <String>{};

  void startMeal() => _mealTokens.clear();

  bool fits(CuratedCandidate c, DietRole role) {
    if (!c.entry.roles.contains(role)) return false;
    if (_used.contains(c.id)) return false;
    final cap =
        dietFamilyCapFor(c.entry.family, _strategy, foodType: _foodType);
    if (cap != null && (_familyCount[c.entry.family] ?? 0) >= cap) {
      return false;
    }
    return c.tokens.intersection(_mealTokens).isEmpty;
  }

  void take(CuratedCandidate c) {
    _used.add(c.id);
    _familyCount[c.entry.family] = (_familyCount[c.entry.family] ?? 0) + 1;
    _mealTokens.addAll(c.tokens);
  }
}

class CuratedDietPlanGenerator {
  CuratedDietPlanGenerator._(this._repo, this._catalog, this._legacy);

  /// Production singleton (Hive-backed FoodRepository + the real catalog).
  static final CuratedDietPlanGenerator instance = CuratedDietPlanGenerator._(
    FoodRepository.instance,
    kDietPlanCatalog,
    DietPlanGenerator.instance,
  );

  /// Test constructor: inject a repository and, optionally, a catalog.
  factory CuratedDietPlanGenerator.forTest(
    FoodRepository repo, {
    List<CatalogEntry>? catalog,
  }) => CuratedDietPlanGenerator._(
    repo,
    catalog ?? kDietPlanCatalog,
    DietPlanGenerator.forTest(repo),
  );

  final FoodRepository _repo;
  final List<CatalogEntry> _catalog;
  final DietPlanGenerator _legacy;

  static const int _samples = 40;

  /// Diet protein rules: how many times more days a food type WITH slot needs
  /// samples. MEASURED (plan addendum 2026-11-18): at 1x five Keto T10 floor
  /// rows dipped, 3x left one, 5x holds all 30 (with F0371 / F0790 also
  /// filling `mainProtein`); 10x also held but cost ~190 ms a plan against
  /// ~60 ms at 3x, and the plan is built on the phone.
  static const int _needSampleFactor = 5;

  /// AS4b-2, measured (docs/plans/athlete-state-as4b2-usual-foods.md): how
  /// many times more days a type without needs samples with usual foods, the
  /// chance (per sample, in turn) that a place takes one of them, and what a
  /// day without any costs. Taking one always cost up to 0.27 of the protein.
  static const int _usualSampleFactor = 3;
  static const List<double> _usualChances = [1.0, 0.6, 0.3];
  static const double _usualWeight = 0.3;

  /// AS4b-3, measured (docs/plans/athlete-state-as4b3-protein-meal.md): what a
  /// day costs whose `proteinMeal` has no protein at all. It samples the days
  /// of [_usualSampleFactor].
  static const double _proteinMealWeight = 2.0;

  /// How many generate() calls fell back to the legacy generator (test seam;
  /// the archetype matrix asserts it stays 0).
  int lastFallbackCount = 0;

  List<DietMealPlan> generate(DietPlanInputs inputs) =>
      generatePlan(inputs).meals;

  /// Diet plan Unit 3b (docs/plans/diet-strategy-3b.md §3.3): the plan and
  /// the strategy it was actually built for. That is Balanced after the
  /// legacy fallback, when a Low carb / Keto request has no carb target, and
  /// for a Keto request with a vegan preference: no vegan keto day exists in
  /// the catalog and this request carries only the Keto carb target, so the
  /// honest answer is a Balanced plan (the screen shows its fallback line;
  /// the screen itself asks for Low carb with the Low carb target, plan
  /// §3.5, round 3 finding 3).
  ({List<DietMealPlan> meals, DietStrategy builtFor}) generatePlan(
    DietPlanInputs request,
  ) {
    final inputs = _normalised(request);
    final meals = _generate(inputs);
    return (
      meals: meals.plans,
      builtFor: meals.fellBack ? DietStrategy.balanced : inputs.strategy,
    );
  }

  static DietPlanInputs _normalised(DietPlanInputs i) {
    var strategy = i.strategy;
    if (strategy != DietStrategy.balanced &&
        !((i.carbTarget ?? 0) > 0)) {
      strategy = DietStrategy.balanced;
    }
    if (strategy == DietStrategy.keto &&
        foodTypeOf(i.dietPreference) == FoodType.vegan) {
      strategy = DietStrategy.balanced;
    }
    // A slot this day does not have would only cost more samples.
    final meal = i.proteinMeal == null ||
            curatedTemplateForSlot(i.proteinMeal!, strategy: strategy) == null
        ? null
        : i.proteinMeal;
    if (strategy == i.strategy && meal == i.proteinMeal) return i;
    return DietPlanInputs(
      calorieTarget: i.calorieTarget,
      proteinTarget: i.proteinTarget,
      dietPreference: i.dietPreference,
      fiberTarget: i.fiberTarget,
      seed: i.seed,
      strategy: strategy,
      carbTarget: i.carbTarget,
      usualFoods: i.usualFoods,
      proteinMeal: meal,
    );
  }

  /// The foods a plan for [foodType] and this request picks from, and the
  /// strategy it is really built for.
  (DietStrategy, List<CuratedCandidate>) _poolFor(
      FoodType foodType, DietStrategy strategy, double? carbTarget) {
    final inputs = _normalised(DietPlanInputs(
      calorieTarget: 0,
      proteinTarget: 0,
      dietPreference: foodType.storageKey,
      strategy: strategy,
      carbTarget: carbTarget,
    ));
    return (
      inputs.strategy,
      _candidates(inputs.dietPreference, inputs.strategy),
    );
  }

  /// The ids of those foods.
  Set<String> foodIdsFor({
    required FoodType foodType,
    required DietStrategy strategy,
    required double? carbTarget,
  }) =>
      {for (final c in _poolFor(foodType, strategy, carbTarget).$2) c.id};

  /// AS4b-2: how many of the day's required places foods of [usualFoods] can
  /// fill at once. One walk over the slots, the first that fits, no draw. A
  /// place the food type keeps for egg, meat or fish counts too, so a plan can
  /// hold fewer (docs/plans/athlete-state-as4b2-usual-foods.md, D4).
  int usualPlaces({
    required FoodType foodType,
    required DietStrategy strategy,
    required double? carbTarget,
    required Set<String> usualFoods,
  }) {
    final (builtFor, all) = _poolFor(foodType, strategy, carbTarget);
    final pool = [
      for (final c in all)
        if (usualFoods.contains(c.id)) c,
    ];
    final day = _DayPicks(builtFor, foodType);
    var places = 0;
    for (final t in curatedTemplatesFor(builtFor)) {
      day.startMeal();
      for (final role in t.required) {
        for (final c in pool) {
          if (!day.fits(c, role)) continue;
          day.take(c);
          places++;
          break;
        }
      }
    }
    return places;
  }

  ({List<DietMealPlan> plans, bool fellBack}) _generate(DietPlanInputs inputs) {
    final rng = Random(inputs.seed ?? DateTime.now().day);
    final pool = _candidates(inputs.dietPreference, inputs.strategy);
    // Diet protein rules: the slots whose protein role must come from given
    // families, drawn ONCE from the plan's own stream before the sampling
    // loop. Veg and Vegan draw nothing and get an empty map.
    final needs = slotNeedsFor(foodTypeOf(inputs.dietPreference), rng);

    List<_SizedSlot>? best;
    var bestScore = double.infinity;
    // A need discards the sampled days that cannot meet it (an egg taken at a
    // snack first, a Keto pool of 3 egg dishes), so a type with needs samples
    // more days to keep the best-of choice as good as before. Veg and Vegan
    // have no needs and keep exactly _samples (byte-identical).
    // Usual foods: only those of this pool. With them or a meal that must get
    // its protein, more days for a type without needs, so the best-of choice
    // still finds a day on target.
    final usual = {
      for (final c in pool)
        if (inputs.usualFoods.contains(c.id)) c.id,
    };
    final samples = _samples *
        (needs.isNotEmpty
            ? _needSampleFactor
            : usual.isNotEmpty || inputs.proteinMeal != null
                ? _usualSampleFactor
                : 1);
    for (var i = 0; i < samples; i++) {
      final day = _sampleDay(pool, inputs, rng, needs, usual,
          _usualChances[i % _usualChances.length]);
      if (day == null) continue;
      var score = _dayScore(day, inputs);
      if (usual.isNotEmpty) score += _usualWeight * (1 - _shareOf(day, usual));
      if (inputs.proteinMeal != null) {
        score += _proteinMealWeight * _proteinShortOf(day, inputs);
      }
      if (score < bestScore) {
        bestScore = score;
        best = day;
      }
    }
    if (best == null) {
      lastFallbackCount++;
      debugPrint('[CuratedDietPlanGenerator] no valid sample, legacy fallback');
      return (plans: _legacy.generate(inputs), fellBack: true);
    }
    return (
      plans: best.map((s) => _toPlan(s, inputs)).toList(),
      fellBack: false,
    );
  }

  /// Catalog entries whose row exists and passes the diet preference.
  List<CuratedCandidate> _candidates(
    String dietPreference,
    DietStrategy strategy,
  ) {
    final out = <CuratedCandidate>[];
    for (var i = 0; i < _catalog.length; i++) {
      final e = _catalog[i];
      final row = _repo.getById(e.foodId);
      if (row == null || row.isEmpty) continue; // stale box: skip, never throw
      // Unit 3b: Balanced never sees a low-carb-only food, so its pool (and
      // every Balanced plan) is unchanged.
      if (!generatorOffered(e, strategy)) continue;
      if (!DietPlanGenerator.passesDiet(row, dietPreference,
          family: e.family)) {
        continue;
      }
      final c = CuratedCandidate(e, row, i);
      // Keto: no item over the cap at its smallest portion (added fats too:
      // none is over it today, so an exemption would protect nothing).
      if (strategy == DietStrategy.keto &&
          c.carbs * e.portions.reduce(min) > kKetoItemCarbCap) {
        continue;
      }
      out.add(c);
    }
    return out;
  }

  List<_SizedSlot>? _sampleDay(
    List<CuratedCandidate> pool,
    DietPlanInputs inputs,
    Random rng,
    SlotNeeds needs,
    Set<String> usual,
    double usualChance,
  ) {
    // Slots are SIZED only after the whole day is picked: sizing is an
    // exhaustive portion walk with no random draw, so a sample that a need
    // discards at lunch or dinner (B-pass finding 1) no longer pays for the
    // slots before it, and the plan is byte-identical either way.
    final chosen = <(CuratedSlotTemplate, List<_Pick>)>[];
    final day = _DayPicks(inputs.strategy, foodTypeOf(inputs.dietPreference));

    // Without usual foods this is the one draw it always was.
    CuratedCandidate draw(List<CuratedCandidate> options) {
      if (usual.isEmpty) return options[rng.nextInt(options.length)];
      final eaten = [
        for (final c in options)
          if (usual.contains(c.id)) c,
      ];
      final from = eaten.isNotEmpty && rng.nextDouble() < usualChance
          ? eaten
          : options;
      return from[rng.nextInt(from.length)];
    }

    for (final t in curatedTemplatesFor(inputs.strategy)) {
      final picks = <_Pick>[];
      day.startMeal();
      // A need applies to the slot's PROTEIN role only, keyed by role and not
      // by slot (the Balanced breakfast has two required roles), and only in
      // the required loop. A slot without a need builds `options` as before
      // with the same single rng call.
      final need = needs[t.slotKey];
      final needRole = t.slotKey == kNeedBreakfast
          ? DietRole.breakfastProtein
          : DietRole.mainProtein;
      for (final role in t.required) {
        var options = pool.where((c) => day.fits(c, role)).toList();
        if (need != null && role == needRole) {
          options =
              options.where((c) => need.contains(c.entry.family)).toList();
        }
        if (options.isEmpty) return null; // a required role is exhausted
        final c = draw(options);
        day.take(c);
        picks.add(_Pick(c, role, false));
      }
      for (final role in t.optional) {
        final options = pool.where((c) => day.fits(c, role)).toList();
        if (options.isEmpty) continue;
        final c = draw(options);
        day.take(c);
        picks.add(_Pick(c, role, true));
      }
      chosen.add((t, picks));
    }
    return [for (final c in chosen) _sizeSlot(c.$1, c.$2, inputs)];
  }

  /// The share of the day's items, those with a portion, that are [usual].
  static double _shareOf(List<_SizedSlot> day, Set<String> usual) {
    var items = 0, eaten = 0;
    for (final s in day) {
      for (var i = 0; i < s.picks.length; i++) {
        if (s.mults[i] <= 0) continue;
        items++;
        if (usual.contains(s.picks[i].cand.id)) eaten++;
      }
    }
    return items == 0 ? 0 : eaten / items;
  }

  /// How far `proteinMeal` is under its share of the day's protein, 0 to 1.
  static double _proteinShortOf(List<_SizedSlot> day, DietPlanInputs inputs) {
    for (final s in day) {
      if (s.template.slotKey != inputs.proteinMeal) continue;
      final share = inputs.proteinTarget * s.template.share;
      return max(0.0, share - s.protein) / max(1.0, share);
    }
    return 0;
  }

  _SizedSlot _sizeSlot(
    CuratedSlotTemplate t,
    List<_Pick> picks,
    DietPlanInputs inputs,
  ) {
    // max(1.0, …): a stored daily_calories of 0 reaches here as 0 and every
    // score would be NaN, leaving bestMults null (B-pass finding 1).
    final slotKcal = max(1.0, inputs.calorieTarget * t.share);
    final slotProt = max(1.0, inputs.proteinTarget * t.share);
    // Unit 3b: a carb ceiling per slot for Low carb / Keto (null = Balanced,
    // whose score is unchanged).
    final carbCap = inputs.strategy == DietStrategy.balanced
        ? null
        : max(1.0, (inputs.carbTarget ?? 0) * t.share);
    final options = [
      for (final p in picks)
        p.optional ? [0.0, ...p.cand.entry.portions] : p.cand.entry.portions,
    ];

    List<double>? bestMults;
    var bestScore = double.infinity;
    var bestK = 0.0, bestP = 0.0, bestC = 0.0;
    final current = List<double>.filled(picks.length, 0);

    void walk(int i, double k, double p, double c) {
      if (i == picks.length) {
        var s =
            3 * (k - slotKcal).abs() / slotKcal +
            max(0.0, slotProt - p) / slotProt +
            0.3 * max(0.0, p - 1.3 * slotProt) / slotProt;
        if (carbCap != null) s += 5 * max(0.0, c - carbCap) / carbCap;
        if (s < bestScore) {
          bestScore = s;
          bestMults = List.of(current);
          bestK = k;
          bestP = p;
          bestC = c;
        }
        return;
      }
      for (final m in options[i]) {
        current[i] = m;
        walk(i + 1, k + picks[i].cand.kcal * m, p + picks[i].cand.protein * m,
            c + picks[i].cand.carbs * m);
      }
    }

    walk(0, 0, 0, 0);
    var fiber = 0.0;
    for (var i = 0; i < picks.length; i++) {
      fiber += picks[i].cand.fiber * bestMults![i];
    }
    return _SizedSlot(t, picks, bestMults!, bestK, bestP, fiber, bestC);
  }

  double _dayScore(List<_SizedSlot> day, DietPlanInputs inputs) {
    final t = max(1, inputs.calorieTarget).toDouble();
    final p = max(1, inputs.proteinTarget).toDouble();
    final k = day.fold(0.0, (a, s) => a + s.kcal);
    final pr = day.fold(0.0, (a, s) => a + s.protein);
    // Fiber: aim at 80 % of the profile target; the tests floor it at 70 %,
    // the floor the legacy generator's Pass 5 enforced (d3c7a9). A meat +
    // white-rice day measured 17 g against 30 g before this term.
    final f = max(1, inputs.fiberTarget).toDouble();
    final fib = day.fold(0.0, (a, s) => a + s.fiber);
    // Calorie band (Unit 2a): beyond +/-8 % of target a day pays a steep
    // extra cost, so protein can never buy a day outside the tests' band
    // (a 1500 kcal pescatarian day measured 1.11 x target without it).
    final kErr = (k - t).abs() / t;
    if (inputs.strategy == DietStrategy.balanced) {
      return 3 * kErr +
          20 * max(0.0, kErr - 0.08) +
          2 * max(0.0, 0.95 * p - pr) / p +
          max(0.0, pr - 1.15 * p) / p +
          3 * max(0.0, 0.8 * f - fib) / f;
    }
    // Unit 3b: a carb ceiling (10 % over the target) and a lower fiber aim
    // (keto 50 %, low carb 70 % of the profile target: grains and fruit are
    // the main fiber sources these strategies drop).
    final ct = max(1.0, inputs.carbTarget ?? 0);
    final cs = day.fold(0.0, (a, s) => a + s.carbs);
    final fiberAim = inputs.strategy == DietStrategy.keto ? 0.5 : 0.7;
    return 3 * kErr +
        20 * max(0.0, kErr - 0.08) +
        2 * max(0.0, 0.95 * p - pr) / p +
        max(0.0, pr - 1.15 * p) / p +
        3 * max(0.0, fiberAim * f - fib) / f +
        10 * max(0.0, cs - 1.1 * ct) / ct;
  }

  DietMealPlan _toPlan(_SizedSlot s, DietPlanInputs inputs) {
    final items = <DietPlanFoodItem>[];
    for (var i = 0; i < s.picks.length; i++) {
      final m = s.mults[i];
      if (m <= 0) continue;
      items.add(s.picks[i].cand.toItem(m, s.picks[i].role));
    }
    return DietMealPlan(
      name: s.template.name,
      slotKey: s.template.slotKey,
      items: items,
      targetCalories: (inputs.calorieTarget * s.template.share).round(),
      targetProtein: (inputs.proteinTarget * s.template.share).round(),
    );
  }
}

/// The Diet Plan screen's generator seed: stable for a calendar day (the
/// plan you open is the plan you saw this morning) and different for each
/// Regenerate tap that day.
int dietPlanSeed(DateTime now, int regenerations) =>
    DateTime(now.year, now.month, now.day).hashCode + 7919 * regenerations;

// ── Serving descriptions ──────────────────────────────────────────────────

const Map<String, String> _plurals = {
  'cup': 'cups',
  'bowl': 'bowls',
  'glass': 'glasses',
  'plate': 'plates',
  'piece': 'pieces',
  'handful': 'handfuls',
  'roti': 'rotis',
  'chilla': 'chillas',
  'dosa': 'dosas',
  'paratha': 'parathas',
  'uttapam': 'uttapams',
  'appam': 'appams',
  'drumstick': 'drumsticks',
  'egg': 'eggs',
  'slice': 'slices',
  'phulka': 'phulkas',
  'adai': 'adais',
  'thalipeeth': 'thalipeeths',
  'pesarattu': 'pesarattus',
  'puttu': 'puttus',
  'omelette': 'omelettes',
};

/// Units whose scaled count must be a whole number (T7 sweep).
const Set<String> kCountableServingUnits = {
  ..._pluralKeys,
  'idli',
  'idiyappam',
  'dates',
  'figs',
  'almonds',
  'cashews',
  'halves',
  'pieces',
  'eggs',
  'whites',
  'dosas',
};
const Set<String> _pluralKeys = {
  'roti',
  'chilla',
  'dosa',
  'paratha',
  'uttapam',
  'appam',
  'drumstick',
  'egg',
  'slice',
  'phulka',
  'adai',
  'thalipeeth',
  'pesarattu',
  'puttu',
  'omelette',
  'piece',
};

final RegExp _servingRe = RegExp(
  r'^(\d+/\d+|\d+(?:\.\d+)?)( ?)([A-Za-z][A-Za-z ]*?)(?: \((\d+/\d+|\d+(?:\.\d+)?) ([^)]*)\))?$',
);

double _parseQty(String s) {
  if (s.contains('/')) {
    final parts = s.split('/');
    return double.parse(parts[0]) / double.parse(parts[1]);
  }
  return double.parse(s);
}

/// Formats a quantity: whole numbers plainly, quarters as fractions
/// (`1/2`, `3/4`, `1 1/2`), anything else to two decimals.
String formatServingQty(double v) {
  final quarters = v * 4;
  if ((quarters - quarters.round()).abs() > 1e-9) {
    // `1.0005` rounds to "1.00": strip the zeros AND the dot ("1", never "1.").
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }
  final q = quarters.round();
  final whole = q ~/ 4;
  final rem = q % 4;
  if (rem == 0) return '$whole';
  final frac = const {1: '1/4', 2: '1/2', 3: '3/4'}[rem]!;
  return whole == 0 ? frac : '$whole $frac';
}

/// True when [desc] parses under the serving grammar (catalog descriptors
/// must; pinned by the T7 sweep).
bool servingDescParses(String desc) => _servingRe.hasMatch(desc);

/// Scales a standard serving description by multiplier [m]:
/// `1 roti`×3 → `3 rotis`, `1/2 cup`×1.5 → `3/4 cup`,
/// `1 cup (2 eggs)`×2 → `2 cups (4 eggs)`, `100g`×1.5 → `150g`.
/// The unit is pluralised only when the original quantity is ≤ 1 (so
/// `3 egg whites`×2 → `6 egg whites`). An unparseable description is
/// returned with a `× m` prefix (never reached by catalog rows — T7).
String scaleServingDesc(String desc, double m) {
  if ((m - 1).abs() < 1e-9) return desc;
  final match = _servingRe.firstMatch(desc);
  if (match == null) return '${formatServingQty(m)} × $desc';
  final qty = _parseQty(match.group(1)!);
  final sep = match.group(2)!;
  var unit = match.group(3)!.trim();
  final newQty = qty * m;
  // 0.005 of slack: `0.667 x 1.5` = 1.0005 shows as "1" and stays singular.
  if (qty <= 1 && newQty > 1.005) {
    final words = unit.split(' ');
    final last = words.length - 1;
    if (_plurals.containsKey(words[last])) {
      words[last] = _plurals[words[last]]!;
    } else if (_plurals.containsKey(words[0])) {
      words[0] = _plurals[words[0]]!;
    }
    unit = words.join(' ');
  }
  final out = StringBuffer('${formatServingQty(newQty)}$sep$unit');
  if (match.group(4) != null) {
    out.write(
      ' (${formatServingQty(_parseQty(match.group(4)!) * m)} '
      '${match.group(5)})',
    );
  }
  return out.toString();
}
