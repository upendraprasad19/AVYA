// AS1b4 (OI-712), T1: the functions this landing edits return what they
// returned before it. Written and run green on the base commit (352a1fde2)
// before any product edit; it stays green, unchanged, after.
//
//   (a) topFoods with no `slot`       against a reference copy of the base body
//   (b) buildNutritionDays, firstMealDay   as literals recorded on base
//   (c) slotProteinLine               against a verbatim copy of the base body
//
// The reference copies below are the base code. NEVER edit them to make a
// test pass: a difference is the finding. A later landing that changes the
// protein sentence on purpose deletes (c)'s reference in that same batch.
//
// Plan: docs/plans/athlete-state-as1b4.md.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';

// ─────────────────────────────────────────────────────────────────────────
// (a) Reference copy of `topFoods` at 352a1fde2 (nutrition_history.dart
// :709-826) with its three private helpers (`_n` :96, `_FoodAcc` :701,
// `_kindKey` :679). Verbatim but for ONE addition: the optional [hits] set,
// which records the branches a run took, so the test can prove its inputs
// reach them. The public helpers it calls are imported (not edited by AS1b4).
// ─────────────────────────────────────────────────────────────────────────

double _baseN(Object? v) => v is num ? v.toDouble() : 0.0;

String _baseKindKey(String key) =>
    key.length >= 3 && key.endsWith('s') ? key.substring(0, key.length - 1) : key;

class _BaseFoodAcc {
  int count = 0;
  double protein = 0, calories = 0;
  final spellings = <String, int>{};
  final kinds = <String>{};
  String? family;
}

TopFoods baseTopFoods(
  Iterable<Object?> nutritionRows, {
  required String fromDay,
  required String toDay,
  int limit = 8,
  Set<String>? hits,
}) {
  final acc = <String, _BaseFoodAcc>{};
  var withoutItems = 0;
  var items = 0;
  var dayProtein = 0.0;
  for (final raw in nutritionRows) {
    final row = countedRow(raw);
    if (row == null) {
      hits?.add('not_counted');
      continue;
    }
    final day = rowDay(row);
    if (day.compareTo(fromDay) < 0 || day.compareTo(toDay) > 0) {
      hits?.add(day.compareTo(fromDay) < 0 ? 'before_range' : 'after_range');
      continue;
    }
    if (row['meal_type'] is! String) {
      final it = row['items'];
      hits?.add(it is List && it.isNotEmpty
          ? 'typeless_with_items'
          : 'typeless_no_items');
      continue;
    }
    dayProtein += _baseN(row['total_protein']);
    final rowItems = row['items'];
    if (rowItems is! List || rowItems.isEmpty) {
      hits?.add(rowItems is! List ? 'items_not_list' : 'items_empty');
      withoutItems++;
      continue;
    }
    for (final it in rowItems) {
      if (it is! Map) {
        hits?.add('item_not_map');
        continue;
      }
      final name = it['name'];
      if (name is! String) {
        hits?.add('name_not_string');
        continue;
      }
      final key = foodNameKey(name);
      if (key.isEmpty) {
        hits?.add('key_empty');
        continue;
      }
      final (matched, family) = foodFamilyOf(name);
      if (matched) hits?.add(family != null ? 'family' : 'matched_no_family');
      final accKey = matched && family != null ? 'family:$family' : key;
      final a = acc[accKey] ??= _BaseFoodAcc();
      if (matched && family != null) a.family = family;
      a.count++;
      items++;
      a.protein += _baseN(it['protein']);
      a.calories += _baseN(it['calories']);
      a.kinds.add(_baseKindKey(key));
      final shown = name.trim();
      a.spellings[shown] = (a.spellings[shown] ?? 0) + 1;
    }
  }

  // Fold a plural into its singular when both occur ("eggs" -> "egg");
  // family rows are already folded.
  for (final key in acc.keys.toList()) {
    if (key.startsWith('family:')) continue;
    if (!key.endsWith('s') || key.length < 3) {
      if (key.endsWith('s')) hits?.add('short_s_key');
      continue;
    }
    final singular = acc[key.substring(0, key.length - 1)];
    if (singular == null) {
      hits?.add('plural_no_singular');
      continue;
    }
    hits?.add('plural_folded');
    final plural = acc.remove(key)!;
    singular.count += plural.count;
    singular.protein += plural.protein;
    singular.calories += plural.calories;
    singular.kinds.addAll(plural.kinds);
    plural.spellings.forEach(
        (s, n) => singular.spellings[s] = (singular.spellings[s] ?? 0) + n);
  }

  String display(_BaseFoodAcc a) {
    if (a.family != null) {
      if (a.kinds.length >= 2) hits?.add('family_kinds_2');
      return a.family!;
    }
    final entries = a.spellings.entries.toList()
      ..sort((x, y) {
        final byCount = y.value.compareTo(x.value);
        return byCount != 0 ? byCount : x.key.compareTo(y.key);
      });
    if (entries.length > 1 && entries[0].value == entries[1].value) {
      hits?.add('spelling_tie');
    }
    return entries.first.key;
  }

  final itemProtein = acc.values.fold(0.0, (s, a) => s + a.protein);
  final stats = [
    for (final a in acc.values)
      FoodStat(
        name: display(a),
        count: a.count,
        protein: a.protein,
        calories: a.calories,
        kinds: a.family != null ? a.kinds.length : 1,
        isFamily: a.family != null,
        proteinShare: itemProtein > 0 ? a.protein / itemProtein : 0,
      ),
  ];
  if (stats.length > limit) hits?.add('more_than_limit');
  if (stats.any((s) => s.protein <= 0)) hits?.add('protein_zero_food');
  int byName(FoodStat x, FoodStat y) => x.name.compareTo(y.name);
  final most = [...stats]..sort((x, y) {
      final c = y.count.compareTo(x.count);
      return c != 0 ? c : byName(x, y);
    });
  final protein = [
    for (final s in stats)
      if (s.protein > 0) s,
  ]..sort((x, y) {
      final c = y.protein.compareTo(x.protein);
      return c != 0 ? c : byName(x, y);
    });

  // Concentration over the FULL sorted list (not the shown rows).
  ({int foods, double share})? concentration;
  if (items >= kConcentrationMinItems &&
      itemProtein > 0 &&
      dayProtein > 0 &&
      itemProtein >= dayProtein * 0.5) {
    var sum = 0.0;
    for (var i = 0; i < protein.length; i++) {
      sum += protein[i].proteinShare;
      if (sum >= kConcentrationShare) {
        if (i + 1 <= kConcentrationMaxFoods) {
          concentration = (foods: i + 1, share: sum);
          hits?.add('conc_set');
        } else {
          hits?.add('conc_past_max_foods');
        }
        break;
      }
    }
  } else if (items < kConcentrationMinItems) {
    hits?.add('conc_under_min_items');
  } else if (itemProtein <= 0) {
    hits?.add('conc_item_protein_0');
  } else if (dayProtein <= 0) {
    hits?.add('conc_day_protein_0');
  } else {
    hits?.add('conc_under_half');
  }
  return TopFoods(
    mostLogged: most.take(limit).toList(),
    topProtein: protein.take(limit).toList(),
    mealsWithoutItems: withoutItems,
    concentration: concentration,
  );
}

/// The 7 `FoodStat` fields of base, exact (no rounding: the same additions in
/// the same order give the same doubles, so a reordered sum shows).
List<Object?> statOf(FoodStat s) => [
      s.name,
      s.count,
      s.protein,
      s.calories,
      s.kinds,
      s.isFamily,
      s.proteinShare,
    ];

/// The 4 `TopFoods` fields of base.
Map<String, Object?> foodsOf(TopFoods f) => {
      'mostLogged': [for (final s in f.mostLogged) statOf(s)],
      'topProtein': [for (final s in f.topProtein) statOf(s)],
      'mealsWithoutItems': f.mealsWithoutItems,
      'concentration': f.concentration == null
          ? null
          : [f.concentration!.foods, f.concentration!.share],
    };

// ── Inputs ───────────────────────────────────────────────────────────────

Map<String, Object?> item(Object? name, {double p = 0, double c = 0}) =>
    {'name': name, 'protein': p, 'calories': c};

Map<String, Object?> row(
  String date,
  Object? mealType, {
  double kcal = 0,
  double protein = 0,
  double carbs = 0,
  double fat = 0,
  double fiber = 0,
  Object? items,
  bool typed = true,
}) =>
    {
      'date': date,
      if (typed) 'meal_type': mealType,
      'total_calories': kcal,
      'total_protein': protein,
      'total_carbs': carbs,
      'total_fat': fat,
      'total_fiber': fiber,
      'items': ?items,
    };

/// Fixture one: four slots, a family with two kinds (whey), a plural fold
/// (egg / eggs), a spelling tie, rows without items, a typeless row that HAS
/// items, a saved meal, rows out of range, junk.
List<Object?> fixtureOne() => [
      row('2026-11-02', 'breakfast', kcal: 420, protein: 31, items: [
        item('Banana', p: 1, c: 100),
        item('Whey protein powder', p: 25, c: 120),
        item('Oats (40 g)', p: 5, c: 150),
      ]),
      row('2026-11-02', 'Lunch', kcal: 650, protein: 28, items: [
        item('Rice', p: 4, c: 250),
        item('Roti x2', p: 6, c: 200),
        item('Coconut milk', p: 2, c: 180),
        item('Chips', p: 2, c: 150),
      ]),
      row('2026-11-02', 'snack', kcal: 150, protein: 2, items: [
        item('Bananas', p: 2, c: 200),
        item('Tea', p: 0, c: 50),
        item('egg free cake', p: 3, c: 300),
      ]),
      row('2026-11-03', 'breakfast', kcal: 380, protein: 39, items: [
        item('banana ', p: 1, c: 100),
        item('Whey protein isolate', p: 27, c: 110),
      ]),
      row('2026-11-03', 'dinner', kcal: 700, protein: 45, items: [
        item('Paneer bhurji', p: 22, c: 320),
        item('roti (2 pieces)', p: 6, c: 200),
        item('Rice', p: 4, c: 250),
      ]),
      row('2026-11-04', 'breakfast', kcal: 300, protein: 12), // no items key
      row('2026-11-04', 'lunch', kcal: 500, protein: 20, items: const []),
      row('2026-11-04', 'mid_morning', kcal: 90, protein: 1, items: [
        item('Bananas', p: 2, c: 180),
        item('', p: 9, c: 9),
        item(7, p: 9, c: 9),
        'not a map',
        item('As', p: 1, c: 10),
      ]),
      row('2026-11-04', null, kcal: 400, protein: 30, typed: false, items: [
        item('Rice', p: 4, c: 250),
        item('Ghost food', p: 24, c: 330),
      ]),
      row('2026-11-04', null, kcal: 50, typed: false),
      row('2026-11-05', 'dinner', kcal: 610, protein: 40, items: [
        item('Chicken curry', p: 30, c: 350),
        item('Rice', p: 4, c: 250),
        item('Sprouts salad', p: 6, c: 70),
      ]),
      {
        ...row('2026-11-03', 'lunch', kcal: 999, protein: 99, items: [
          item('Rice', p: 4, c: 250),
        ]),
        'is_saved_meal': true,
      },
      row('2026-10-31', 'lunch', kcal: 100, protein: 5, items: [
        item('Rice', p: 4, c: 250),
      ]),
      row('2026-12-01', 'lunch', kcal: 100, protein: 5, items: [
        item('Rice', p: 4, c: 250),
      ]),
      // A legacy one-day target override: a date, no meal type, no totals.
      {'date': '2026-11-05', 'delta_kcal': -200, 'reason': 'x'},
      'a string',
      null,
    ];

/// Fixture two: one food dominates the protein (a concentration is reported).
List<Object?> fixtureTwo() => [
      for (var d = 1; d <= 6; d++) ...[
        row('2026-10-0$d', 'breakfast', kcal: 300, protein: 30, items: [
          item('Whey protein', p: 25, c: 120),
          item(d.isEven ? 'Toasts' : 'Toast', p: 3, c: 70),
        ]),
        row('2026-10-0$d', d.isEven ? 'lunch' : 'dinner',
            kcal: 500, protein: 14, items: [
          item('Rice', p: 4, c: 250),
          item(d < 4 ? 'Sabzi' : 'Salad', p: 2, c: 120),
        ]),
      ],
      row('2026-10-03', 'snacks', kcal: 120, protein: 1, items: [
        item('Apple', p: 0.5, c: 95),
      ]),
    ];

const _names = <Object?>[
  'Egg', 'eggs', 'Eggs ', 'Whey protein', 'whey isolate', 'Coconut milk',
  'egg free cake', 'Dal', 'dal', 'Rice', 'rice', 'Roti x2', 'roti (2 pieces)',
  'Banana', 'Bananas', 'Toast', 'Toasts', 'Chips', 'As', 'Tea', '', '   ',
  '(x)', 'Paneer', 'Chicken curry', 'Milk', 'Oats', 'Apple', 'Poha', 'Upma',
  'Idli', 'Dosa', 'Sambar', 'Khichdi', 'Curd rice', 42,
];
const _types = <Object?>[
  'breakfast', 'lunch', 'dinner', 'snacks', 'snack', 'Lunch', 'mid_morning', '',
];

/// A generated row list. [mode] bends the protein numbers so that every arm
/// of the concentration guard is reached across the modes.
List<Object?> generated(int seed) {
  final r = math.Random(seed);
  final mode = seed % 6;
  final rows = <Object?>[];
  final n = mode == 0 ? r.nextInt(4) : 6 + r.nextInt(18);
  for (var i = 0; i < n; i++) {
    final day = 1 + r.nextInt(12);
    // Days 1-2 and 11-12 fall outside the range the test asks for.
    final date = '2026-09-${day.toString().padLeft(2, '0')}';
    final roll = r.nextInt(100);
    final typed = roll >= 6;
    Object? items;
    final shape = r.nextInt(12);
    if (shape == 0) {
      items = null;
    } else if (shape == 1) {
      items = const <Object?>[];
    } else if (shape == 2) {
      items = 'not a list';
    } else {
      items = <Object?>[
        for (var k = 0, m = 1 + r.nextInt(5); k < m; k++)
          r.nextInt(25) == 0
              ? 'junk'
              : item(
                  // Mode 4: ten or more foods of equal protein.
                  mode == 4
                      ? _names[9 + r.nextInt(26)]
                      : _names[r.nextInt(_names.length)],
                  p: mode == 3
                      ? 0
                      : mode == 4
                          ? 10
                          : r.nextInt(6) == 0
                              ? 0
                              : (r.nextInt(300) / 10),
                  c: r.nextInt(400).toDouble(),
                ),
      ];
    }
    final total = mode == 1
        ? 0.0
        : mode == 2
            ? 5000.0
            : r.nextInt(60).toDouble();
    final base = row(date, _types[r.nextInt(_types.length)],
        kcal: r.nextInt(900).toDouble(),
        protein: total,
        items: items,
        typed: typed);
    rows.add(roll < 3 ? {...base, 'is_saved_meal': true} : base);
  }
  return rows;
}

// ─────────────────────────────────────────────────────────────────────────
// (c) The base body of `slotProteinLine`, verbatim (352a1fde2,
// nutrition_history_views.dart:195-215).
// ─────────────────────────────────────────────────────────────────────────

String? baseSlotProteinLine(List<JudgedDay> days) {
  final avgs = slotProteinAverages(days);
  if (avgs.isEmpty) return null;
  final t = latestTarget(days);
  if (t == null || t.protein <= 0) return null;
  final total = avgs.values.fold(0.0, (a, b) => a + b);
  final need = t.protein * kOnTargetProteinShare;
  if (total >= need) return null;
  var low = 'breakfast';
  for (final s in const ['lunch', 'dinner']) {
    if (avgs[s]! < avgs[low]!) low = s;
  }
  final gap = ((need - total) / 5).ceil() * 5;
  final capped = math.min(gap, kSlotGapCapG);
  final tail = gap > kSlotGapCapG
      ? 'closes part of the gap to 90% of your current ${t.protein.round()} g target.'
      : 'gets you to 90% of your current ${t.protein.round()} g target.';
  return '${_baseCap(low)} is your lowest-protein meal. Adding $capped g there $tail';
}

String _baseCap(String s) => s[0].toUpperCase() + s.substring(1);

DayTarget? targetOf(double? protein) => protein == null
    ? null
    : (calories: 2000, protein: protein, carbs: 250, fat: 60, assumed: false);

NutritionDay fullDay(int i, Map<String, double> pslots, {double kcal = 2000}) =>
    NutritionDay(
      date: dayKeyOf(parseDayKey('2026-10-01')!.add(Duration(days: i))),
      logged: true,
      calories: kcal,
      protein: pslots.values.fold(0.0, (a, b) => a + b),
      proteinBySlot: pslots,
    );

/// [n] full days with the given protein per slot, judged against [target].
List<JudgedDay> proteinDays(int n, Map<String, double> pslots,
        {required double? target}) =>
    judgeDays([for (var i = 0; i < n; i++) fullDay(i, pslots)],
        (_) => targetOf(target), '2099-01-01');

void main() {
  group('(a) topFoods with no slot is the base function', () {
    void same(List<Object?> rows, String from, String to, Set<String> hits) {
      for (final limit in const [8, 3]) {
        final want = baseTopFoods(rows,
            fromDay: from, toDay: to, limit: limit, hits: hits);
        final got = limit == 8
            ? topFoods(rows, fromDay: from, toDay: to)
            : topFoods(rows, fromDay: from, toDay: to, limit: limit);
        expect(foodsOf(got), foodsOf(want));
      }
    }

    test('the two hand fixtures', () {
      final hits = <String>{};
      same(fixtureOne(), '2026-11-01', '2026-11-30', hits);
      same(fixtureTwo(), '2026-10-01', '2026-10-31', hits);
      // What the hand fixtures are built to hold.
      expect(
          hits,
          containsAll(<String>[
            'not_counted', 'before_range', 'after_range',
            'typeless_with_items', 'typeless_no_items', 'items_not_list',
            'items_empty', 'item_not_map', 'name_not_string', 'key_empty',
            'family', 'family_kinds_2', 'matched_no_family', 'plural_folded',
            'plural_no_singular', 'short_s_key', 'spelling_tie',
            'more_than_limit', 'protein_zero_food', 'conc_set',
          ]));
      // Branches that live in imported helpers are read off the input.
      expect(foodFamilyOf('egg free cake'), (false, null),
          reason: 'the family rule rejects a name followed by "free"');
      expect(foodFamilyOf('Coconut milk'), (true, null));
      final one = topFoods(fixtureOne(),
          fromDay: '2026-11-01', toDay: '2026-11-30', limit: 1000);
      expect(one.mostLogged.map((s) => s.name), contains('egg free cake'));
      expect(one.mostLogged.map((s) => s.name), isNot(contains('Ghost food')));
      expect(
          topFoods(fixtureTwo(), fromDay: '2026-10-01', toDay: '2026-10-31')
              .concentration,
          isNotNull);
    });

    test('300 generated row lists reach every branch', () {
      final hits = <String>{};
      for (var seed = 0; seed < 300; seed++) {
        same(generated(seed), '2026-09-03', '2026-09-10', hits);
      }
      expect(
          hits,
          containsAll(<String>[
            'not_counted', 'before_range', 'after_range',
            'typeless_with_items', 'typeless_no_items', 'items_not_list',
            'items_empty', 'item_not_map', 'name_not_string', 'key_empty',
            'family', 'family_kinds_2', 'matched_no_family', 'plural_folded',
            'plural_no_singular', 'short_s_key', 'spelling_tie',
            'more_than_limit', 'protein_zero_food', 'conc_set',
            'conc_past_max_foods', 'conc_under_min_items',
            'conc_item_protein_0', 'conc_day_protein_0', 'conc_under_half',
          ]));
    });
  });

  group('(b) buildNutritionDays and firstMealDay are what they were', () {
    /// One day per case; the type values a stored row can carry.
    List<Object?> typeRows() => [
          // 11-01: every slot, mixed spellings.
          row('2026-11-01', 'breakfast', kcal: 400, protein: 20, carbs: 50, fat: 10, fiber: 4),
          row('2026-11-01', 'Lunch', kcal: 600, protein: 30, carbs: 70, fat: 20, fiber: 6),
          row('2026-11-01', 'dinner', kcal: 700, protein: 35, carbs: 80, fat: 25, fiber: 7),
          row('2026-11-01', 'snack', kcal: 100, protein: 2, carbs: 20, fat: 1, fiber: 1),
          row('2026-11-01', 'mid_morning', kcal: 50, protein: 1, carbs: 10, fat: 0.5, fiber: 0.5),
          // 11-02: '' and a trailing space are Strings: meal rows in snacks.
          row('2026-11-02', '', kcal: 120, protein: 3),
          row('2026-11-02', 'Breakfast ', kcal: 130, protein: 4),
          // 11-03: a present-null key, a number, a List: not meal rows.
          row('2026-11-03', null, kcal: 210, protein: 5),
          row('2026-11-03', 3, kcal: 220, protein: 6),
          row('2026-11-03', const ['lunch'], kcal: 230, protein: 7),
          // 11-04: logged only by a typeless row with calories.
          row('2026-11-04', null, kcal: 400, protein: 30, typed: false),
          // 11-05: logged only by a 0-kcal meal row.
          row('2026-11-05', 'breakfast'),
          // 11-06: only a legacy override row (a date, no type, no totals).
          {'date': '2026-11-06', 'delta_kcal': -200, 'reason': 'x'},
          // 11-07: water only (no row). 11-08: a saved meal with a type.
          {...row('2026-11-08', 'lunch', kcal: 999, protein: 99), 'is_saved_meal': true},
          // Out of range.
          row('2026-10-31', 'lunch', kcal: 111, protein: 1),
          row('2026-11-10', 'lunch', kcal: 112, protein: 1),
          'a string',
          null,
        ];

    test('every existing field of every day', () {
      final days = buildNutritionDays(typeRows(), const {'2026-11-07': 1750, '2026-11-01': 500},
          fromDay: '2026-11-01', toDay: '2026-11-09');
      expect([for (final d in days) dayOf(d)], kTypeRowDays);
    });

    test('firstMealDay over each type value', () {
      String? first(Object? type, {bool typed = true}) => firstMealDay([
            row('2026-03-01', type, kcal: 100, typed: typed),
            row('2026-03-09', 'lunch', kcal: 100),
          ]);
      expect(first('lunch'), '2026-03-01');
      expect(first(''), '2026-03-01');
      expect(first('Breakfast '), '2026-03-01');
      expect(first('mid_morning'), '2026-03-01');
      expect(first(null), '2026-03-09');
      expect(first(null, typed: false), '2026-03-09');
      expect(first(3), '2026-03-09');
      expect(first(const ['lunch']), '2026-03-09');
      expect(firstMealDay(typeRows()), '2026-10-31');
    });
  });

  group('(c) slotProteinLine is the base sentence for every input', () {
    test('the grid: 5^4 slot values x 7 targets x 3 day counts', () {
      const levels = [0.0, 7.5, 20.0, 22.5, 33.0];
      const targets = <double?>[null, -5, 0, 61.4, 100, 120.5, 180];
      var cells = 0, lines = 0, capped = 0, uncapped = 0;
      var atNeed = 0, gap30 = 0, gap35 = 0, tie2 = 0, tie3 = 0;
      final lows = <String>{};
      for (final b in levels) {
        for (final l in levels) {
          for (final d in levels) {
            for (final s in levels) {
              for (final target in targets) {
                for (final n in const [2, 3, 5]) {
                  final days = proteinDays(
                      n,
                      {'breakfast': b, 'lunch': l, 'dinner': d, 'snacks': s},
                      target: target);
                  final want = baseSlotProteinLine(days);
                  expect(slotProteinLine(days), want,
                      reason: 'b=$b l=$l d=$d s=$s target=$target n=$n');
                  cells++;
                  if (n < 3 || target == null || target <= 0) continue;
                  final total = b + l + d + s;
                  final need = target * kOnTargetProteinShare;
                  if (total == need) {
                    atNeed++;
                    expect(want, isNull);
                  }
                  if (want == null) continue;
                  lines++;
                  want.contains('closes part') ? capped++ : uncapped++;
                  lows.add(want.split(' ').first);
                  final gap = ((need - total) / 5).ceil() * 5;
                  if (gap == 30) gap30++;
                  if (gap == 35) gap35++;
                  final low = math.min(b, math.min(l, d));
                  final atLow = [b, l, d].where((v) => v == low).length;
                  if (atLow == 2) tie2++;
                  if (atLow == 3) tie3++;
                }
              }
            }
          }
        }
      }
      expect(cells, 5 * 5 * 5 * 5 * 7 * 3);
      expect(cells, 13125);
      // The grid reaches every branch and every boundary.
      expect(lines, greaterThan(0));
      expect(capped, greaterThan(0));
      expect(uncapped, greaterThan(0));
      expect(lows, {'Breakfast', 'Lunch', 'Dinner'});
      expect(atNeed, greaterThan(0), reason: 'total == need exactly');
      expect(gap30, greaterThan(0), reason: 'the last uncapped gap');
      expect(gap35, greaterThan(0), reason: 'the first capped gap');
      expect(tie2, greaterThan(0));
      expect(tie3, greaterThan(0));
    });

    test('named rows: a non-full day among the days, a target that stops', () {
      const p = {'breakfast': 5.0, 'lunch': 25.0, 'dinner': 30.0, 'snacks': 0.0};
      // Three full days and one day under the partial floor (not full).
      final mixed = judgeDays([
        fullDay(0, p),
        fullDay(1, p),
        fullDay(2, const {'breakfast': 1}, kcal: 100),
        fullDay(3, p),
      ], (_) => targetOf(100), '2099-01-01');
      expect(mixed.where((j) => j.isComplete).length, 3);
      expect(slotProteinLine(mixed), baseSlotProteinLine(mixed));
      expect(slotProteinLine(mixed), isNotNull);
      // Two full days and one partial: under the 3-day bar.
      final short = mixed.sublist(1);
      expect(slotProteinLine(short), baseSlotProteinLine(short));
      expect(slotProteinLine(short), isNull);
      // No target on the last day: latestTarget walks back to the day before.
      final days = [fullDay(0, p), fullDay(1, p), fullDay(2, p), fullDay(3, p)];
      final stops = judgeDays(days,
          (day) => day == days.last.date ? null : targetOf(100), '2099-01-01');
      expect(stops.last.target, isNull);
      expect(slotProteinLine(stops), baseSlotProteinLine(stops));
      expect(slotProteinLine(stops), isNotNull);
    });

    test('literal sentences', () {
      String? line(Map<String, double> p, double? target, {int n = 3}) =>
          slotProteinLine(proteinDays(n, p, target: target));
      expect(
          line({'breakfast': 20, 'lunch': 25, 'dinner': 30, 'snacks': 0}, 100),
          'Breakfast is your lowest-protein meal. Adding 15 g there gets you '
          'to 90% of your current 100 g target.');
      expect(
          line({'breakfast': 5, 'lunch': 25, 'dinner': 30, 'snacks': 0}, 100),
          'Breakfast is your lowest-protein meal. Adding 30 g there gets you '
          'to 90% of your current 100 g target.');
      expect(
          line({'breakfast': 30, 'lunch': 5, 'dinner': 10, 'snacks': 0}, 100),
          'Lunch is your lowest-protein meal. Adding 30 g there closes part '
          'of the gap to 90% of your current 100 g target.');
      // A tie: breakfast, then lunch, then dinner.
      expect(
          line({'breakfast': 30, 'lunch': 10, 'dinner': 10, 'snacks': 0}, 100),
          startsWith('Lunch is your lowest-protein meal.'));
      // A target that is not a whole number prints rounded.
      expect(
          line({'breakfast': 10, 'lunch': 20, 'dinner': 20, 'snacks': 0}, 61.4),
          'Breakfast is your lowest-protein meal. Adding 10 g there gets you '
          'to 90% of your current 61 g target.');
      // Nulls: at the bar, no target, a zero target, two full days.
      expect(
          line({'breakfast': 30, 'lunch': 30, 'dinner': 30, 'snacks': 0}, 100),
          isNull);
      expect(line({'breakfast': 5, 'lunch': 5, 'dinner': 5, 'snacks': 0}, null),
          isNull);
      expect(line({'breakfast': 5, 'lunch': 5, 'dinner': 5, 'snacks': 0}, 0),
          isNull);
      expect(
          line({'breakfast': 5, 'lunch': 5, 'dinner': 5, 'snacks': 0}, 100, n: 2),
          isNull);
    });
  });
}

/// The ten `NutritionDay` fields of base.
List<Object?> dayOf(NutritionDay d) => [
      d.date,
      d.logged,
      d.calories,
      d.protein,
      d.carbs,
      d.fat,
      d.fiber,
      d.waterMl,
      d.caloriesBySlot,
      d.proteinBySlot,
    ];

// Recorded on the base commit 352a1fde2 (see the header).
const List<Object?> kTypeRowDays = [
  ['2026-11-01', true, 1850.0, 88.0, 230.0, 56.5, 18.5, 500,
    {'breakfast': 400.0, 'lunch': 600.0, 'dinner': 700.0, 'snacks': 150.0},
    {'breakfast': 20.0, 'lunch': 30.0, 'dinner': 35.0, 'snacks': 3.0}],
  // '' and 'Breakfast ' are Strings: meal rows, summed under snacks.
  ['2026-11-02', true, 250.0, 7.0, 0.0, 0.0, 0.0, 0, {'snacks': 250.0}, {'snacks': 7.0}],
  // A null, a number, a List: not meal rows; logged by their calories.
  ['2026-11-03', true, 660.0, 18.0, 0.0, 0.0, 0.0, 0, {'snacks': 660.0}, {'snacks': 18.0}],
  ['2026-11-04', true, 400.0, 30.0, 0.0, 0.0, 0.0, 0, {'snacks': 400.0}, {'snacks': 30.0}],
  // Logged by a 0-kcal meal row alone.
  ['2026-11-05', true, 0.0, 0.0, 0.0, 0.0, 0.0, 0, {'breakfast': 0.0}, {'breakfast': 0.0}],
  // The legacy override row: not logged, and yet a `snacks` key.
  ['2026-11-06', false, 0.0, 0.0, 0.0, 0.0, 0.0, 0, {'snacks': 0.0}, {'snacks': 0.0}],
  ['2026-11-07', false, 0.0, 0.0, 0.0, 0.0, 0.0, 1750, <String, double>{}, <String, double>{}],
  ['2026-11-08', false, 0.0, 0.0, 0.0, 0.0, 0.0, 0, <String, double>{}, <String, double>{}],
  ['2026-11-09', false, 0.0, 0.0, 0.0, 0.0, 0.0, 0, <String, double>{}, <String, double>{}],
];
