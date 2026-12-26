// lib/features/nutrition/services/diet_plan_food_search.dart
//
// Diet chart v3 (2026-11-17, docs/plans/diet-chart-v3.md §4.3): the swap
// sheet's "Search any food". Pure: the caller hands in the rows. A pick is the
// USER's choice, so family caps and the carb cap do not filter here (the
// strategy shift and the totals row show the effect).
//
// Rules, in order:
//   * the foodBox copy of a custom food is skipped (`is_custom`); the customBox
//     copy is the one returned, tagged `yours`, never diet-filtered, newest
//     `created_at` winning when two rows share an id;
//   * an own food with an UNKNOWN protein, carbs or fat (programme step 6a) is not
//     offered: the plan's totals would count the unknown as 0 (fiber is not a plan
//     total); `hiddenOwnFoodCount` tells the sheet how many were left out;
//   * a row with `meal_fit == []` is never returned (the editorial "never
//     generated" rows, alcohol);
//   * category `supplements` is returned ONLY as a protein powder (kcal and
//     protein bounds, not UPF) and only when powders are allowed (an adult,
//     Supplements kill switch on); the two generated-shake ids are excluded;
//   * a user who is not an adult never gets whey / gainer / pre-workout /
//     protein bar rows;
//   * the diet filter is `passesDiet` with a family inferred for free egg and
//     fish rows, so eggetarian and pescatarian users can find boiled eggs and
//     fish;
//   * a processed row stays, tagged.
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show compareCustomFoodCreatedAt, customFoodUnknownFields;
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';

import 'diet_plan_generator.dart';
import 'diet_plan_shake.dart';

/// One search result.
class DietPlanSearchHit {
  const DietPlanSearchHit({
    required this.row,
    required this.processed,
    required this.yours,
    required this.powder,
  });

  final Map<String, dynamic> row;
  final bool processed;
  final bool yours;
  final bool powder;

  String get id => row['id'] as String? ?? '';
  String get name => row['name'] as String? ?? id;
}

// ── The ONE name rule for the egg and fish exception (OI-599, plan
// docs/plans/coach-one-rule-batch5.md PR 3). The coach's `suggestMeal` runs
// the SAME three patterns and rewrites through its port
// (supabase/functions/_shared/diet_filter.ts); the fixture
// supabase/functions/_shared/testdata/diet_filter_fixture.json holds these
// strings, so a word changed on one side only fails a test on that side.
// Each constant is the whole regex source, matched on the lower-cased name
// after the rewrites. A word list is a list: a meat or fish name outside it
// behaves as a name with no such word.

/// Egg words (whole words).
const String kSearchEggPattern =
    r'\b(?:egg|eggs|omelette|omelet|bhurji|anda)\b';

/// Fish and seafood words. The first group matches as a substring
/// ("Fishcake" is fish); the words added with the coach's list are whole
/// words unless a substring cannot hide in another food name.
const String kSearchFishPattern =
    r'fish|prawn|shrimp|salmon|tuna|\bcod\b|tilapia|scallop|mussel|anchov|'
    r'halibut|trout|snapper|mahi|macher|\bcrab|lobster|squid|'
    r'sardine|pomfret|rohu|hilsa|surmai|mackerel|oyster|swordfish|'
    r'\bbasa\b|seafood|sushi|sashimi|\bbangda\b|\bbass\b|\beels?\b|unagi|'
    r'octopus|calamari|\bclams?\b|karimeen|\bkatla\b|bhetki|\bilish\b|'
    r'chingri|kolambi|\brawas\b|bombil';

/// Meat words: a name holding one has no egg or fish family.
const String kSearchMeatPattern =
    r'chicken|mutton|lamb|beef|pork|keema|veal|goose|quail|lard|bacon|'
    r'\bham\b|sausage|salami|goat|turkey|pepperoni|kebab|duck|'
    r'murgh|gosht|kheema|kabab|seekh|tangdi|nihari|haleem|rogan|ribs|jerky|'
    r'hot[ -]*dog|frankfurter|mcmuffin|meat|hamburger|\bspam\b|chorizo|'
    r'prosciutto|pastrami|mortadella|wurst|venison|rabbit|kabob|shawarma|'
    r'\bgyros?\b|\bdoner\b|biltong|bresaola';

/// Phrases rewritten, in this order and everywhere they occur, BEFORE the
/// three tests: Bombay duck is a fish; another bird's egg is an egg; the
/// meat of a sea animal is that animal. `$1` in a replacement is the first
/// group of the match.
const List<({String pattern, String replacement})> kSearchNameRewrites = [
  (pattern: r'\bbombay duck\b', replacement: 'bombil'),
  (pattern: r'\b(?:duck|quail|goose)\s+eggs?\b', replacement: 'egg'),
  (
    pattern: r'\b(crab|lobster|prawn|shrimp|fish)[\s-]*meat\b',
    replacement: r'$1',
  ),
];

final RegExp _eggWords = RegExp(kSearchEggPattern);
final RegExp _fishWords = RegExp(kSearchFishPattern);
final RegExp _meatWords = RegExp(kSearchMeatPattern);
final List<({RegExp re, String replacement})> _nameRewrites = [
  for (final r in kSearchNameRewrites)
    (re: RegExp(r.pattern), replacement: r.replacement),
];

/// The egg / fish family a food NAME reads as: none with a meat word, fish
/// when it holds a fish word (also beside an egg word: "Tuna Egg Salad" is
/// for a pescatarian, not an eggetarian), egg for an egg word, else none.
DietFamily? searchNameFamily(String rawName) {
  var name = rawName.toLowerCase();
  for (final r in _nameRewrites) {
    name = name.replaceAllMapped(
      r.re,
      (m) => m.groupCount >= 1
          ? r.replacement.replaceAll(r'$1', m.group(1) ?? '')
          : r.replacement,
    );
  }
  if (_meatWords.hasMatch(name)) return null;
  if (_fishWords.hasMatch(name)) return DietFamily.fish;
  if (_eggWords.hasMatch(name)) return DietFamily.egg;
  return null;
}

/// The family a row counts as for `passesDiet`'s egg and fish exceptions:
/// the catalog family of its id, else [searchNameFamily] of its name.
DietFamily? searchFamilyOf(Map<String, dynamic> row) {
  final id = row['id'] as String?;
  final known = id == null ? null : dietCatalogFamily(id);
  if (known != null) return known;
  return searchNameFamily(row['name'] as String? ?? '');
}

/// Does [row] suit [dietPreference]? The search's whole food-type rule, and
/// the rule the coach's meal suggestions run through their port
/// (`passesFoodType`). An approved COMMUNITY row (sync_community.dart)
/// carries no `is_veg` / `is_vegan` tag, and `passesDiet` lets an untagged
/// row through: it would offer a "Chicken Biryani" to a vegan (B-pass seat B
/// finding 1, latent). The bundled asset is fully tagged (1444 of 1444), so a
/// row whose tag this user's diet depends on is missing is hidden from
/// everyone who is not a non-vegetarian (B-pass delta 6).
bool searchPassesFoodType(Map<String, dynamic> row, String dietPreference) {
  final dietType = foodTypeOf(dietPreference);
  if (dietType != FoodType.nonVeg &&
      (row['is_veg'] == null ||
          (dietType == FoodType.vegan && row['is_vegan'] == null))) {
    return false;
  }
  return DietPlanGenerator.passesDiet(row, dietPreference,
      family: searchFamilyOf(row));
}

final RegExp _minorHidden = RegExp(
    r'whey|protein (?:shake|smoothie|bar|pudding|powder|wafer|waffle|\()|'
    r'max protein|sneaky protein|gainer|pre-?workout|kodiak');

num _n(Object? v) => v is num ? v : 0;

/// A protein powder: a supplements row with the kcal and protein of a scoop of
/// protein (gainers, pre-workouts, creatine, fish oil and processed bars fall
/// out of the bounds).
bool isProteinPowderRow(Map<String, dynamic> row) =>
    row['category'] == 'supplements' &&
    _n(row['calories_std']) <= 210 &&
    _n(row['protein_std']) >= 14 &&
    row['is_ultra_processed'] != true;

/// The own foods by id, the newest `created_at` winning when two rows share an
/// id (the one rule of [searchDietPlanFoods] and [hiddenOwnFoodCount]).
Map<String, Map<String, dynamic>> _newestOwnById(
    List<Map<String, dynamic>> customFoods) {
  final ownById = <String, Map<String, dynamic>>{};
  for (final c in customFoods) {
    final id = c['id'] as String?;
    if (id == null) continue;
    final prev = ownById[id];
    if (prev == null ||
        compareCustomFoodCreatedAt(c['created_at'], prev['created_at']) > 0) {
      ownById[id] = c;
    }
  }
  return ownById;
}

/// OI-652 test seam: the newest-per-id rule, by instant.
@visibleForTesting
Map<String, Map<String, dynamic>> newestOwnByIdForTest(
        List<Map<String, dynamic>> customFoods) =>
    _newestOwnById(customFoods);

/// How many of the user's own foods [searchDietPlanFoods] leaves out because a
/// protein, carbs or fat value is unknown (programme step 6a), whatever the
/// query: the sheet says so instead of letting a food silently vanish. A food
/// already in the plan ([excludeIds]) is left out for that reason, not counted.
int hiddenOwnFoodCount(
  List<Map<String, dynamic>> customFoods, {
  Set<String> excludeIds = const {},
}) {
  var n = 0;
  for (final e in _newestOwnById(customFoods).entries) {
    if (excludeIds.contains(e.key)) continue; // already in the plan
    final name = e.value['name'] as String? ?? '';
    if (name.isEmpty) continue;
    if (customFoodUnknownFields(e.value).isNotEmpty) n++;
  }
  return n;
}

/// Search [foods] (the foodBox rows) and [customFoods] (the customBox rows).
///
/// [adult] is the age test alone (`dietSupplementsEligible` with the switch
/// forced on); [powdersAllowed] is [adult] AND the Supplements kill switch on.
/// [excludeIds] are foods already in the plan (the replaced item is NOT in
/// it).
List<DietPlanSearchHit> searchDietPlanFoods({
  required String query,
  required List<Map<String, dynamic>> foods,
  required List<Map<String, dynamic>> customFoods,
  required String dietPreference,
  required bool adult,
  required bool powdersAllowed,
  Set<String> excludeIds = const {},
  int limit = 40,
}) {
  final tokens = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  bool nameMatches(String name) {
    final n = name.toLowerCase();
    return tokens.every(n.contains);
  }

  // Own foods: newest created_at wins per id.
  final ownById = _newestOwnById(customFoods);
  final out = <DietPlanSearchHit>[];
  for (final c in ownById.values) {
    final id = c['id'] as String;
    if (excludeIds.contains(id)) continue;
    final name = c['name'] as String? ?? '';
    if (name.isEmpty || !nameMatches(name)) continue;
    if (customFoodUnknownFields(c).isNotEmpty) continue;
    out.add(DietPlanSearchHit(
      row: c,
      processed: false,
      yours: true,
      powder: false,
    ));
  }

  final ranked = <({int rank, DietPlanSearchHit hit})>[];
  for (final r in foods) {
    if (r['is_custom'] == true) continue; // the customBox copy is returned
    final id = r['id'] as String?;
    if (id == null || excludeIds.contains(id) || ownById.containsKey(id)) {
      continue;
    }
    final name = r['name'] as String? ?? '';
    if (name.isEmpty) continue;
    final fit = r['meal_fit'];
    if (fit is List && fit.isEmpty) continue; // editorial: never offered
    var powder = false;
    if (r['category'] == 'supplements') {
      if (!powdersAllowed || !isProteinPowderRow(r)) continue;
      if (isSupplementShake(id)) continue; // would read as the generated shake
      powder = true;
    } else if (!adult && _minorHidden.hasMatch(name.toLowerCase())) {
      continue;
    }
    if (tokens.isNotEmpty && !nameMatches(name)) continue;
    if (tokens.isEmpty && !powder) continue; // an empty query lists only powders
    if (!searchPassesFoodType(r, dietPreference)) continue;
    final lower = name.toLowerCase();
    final first = tokens.isEmpty ? '' : tokens.first;
    final rank = tokens.isEmpty
        ? 0
        : lower.startsWith(first)
            ? 0
            : lower.split(RegExp(r'[\s(]+')).any((w) => w.startsWith(first))
                ? 1
                : 2;
    ranked.add((
      rank: rank,
      hit: DietPlanSearchHit(
        row: r,
        processed: r['is_ultra_processed'] == true,
        yours: false,
        powder: powder,
      ),
    ));
  }
  ranked.sort((a, b) {
    final c = a.rank.compareTo(b.rank);
    if (c != 0) return c;
    final l = a.hit.name.length.compareTo(b.hit.name.length);
    return l != 0 ? l : a.hit.id.compareTo(b.hit.id);
  });
  out.addAll(ranked.map((e) => e.hit));
  return out.length > limit ? out.sublist(0, limit) : out;
}
