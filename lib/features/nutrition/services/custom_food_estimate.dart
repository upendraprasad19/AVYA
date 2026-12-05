// Programme step 6c (plan `docs/plans/custom-food-ai-estimate.md`): the PURE rules
// of "Estimate with AI" in the custom food sheet. No Flutter, no I/O.
//
// The call is the existing `food_text_analysis` of `ai-proxy`, whose reply is the
// model's JSON with NO server normaliser: any key can be missing, null, a string
// or negative, `items` can be absent or hold non-maps, and the body can arrive as
// a String. Everything below treats a value it cannot trust as UNKNOWN (the 6a
// contract: unknown is null, never 0), and every number it keeps is inside the
// limits the sheet's own Save validator enforces (`kCustomFood*Per100*`), so a
// filled field can never fail Save with an error about a number nobody typed.
import 'dart:convert';

import 'package:icanbefitter/core/services/custom_food_rules.dart';

/// The five values, per SERVING of [amount] (one decimal), null = unknown.
class CustomFoodEstimate {
  const CustomFoodEstimate({
    required this.amount,
    required this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.fiber,
  });

  /// The serving amount (in the sheet's unit) the numbers are for.
  final double amount;
  final double calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final double? fiber;

  /// The value of the sheet field [field] (`kCustomFoodValueFields`).
  double? valueOf(String field) => switch (field) {
        'calories' => calories,
        'protein' => protein,
        'carbs' => carbs,
        'fat' => fat,
        'fiber' => fiber,
        _ => null,
      };
}

double _round1(double v) => (v * 10).roundToDouble() / 10;

/// `250`, `250.5`: one decimal, a trailing `.0` dropped (what `servingTextFor`
/// shows).
String _fmt(double v) {
  final r = _round1(v);
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

/// Control characters (and the Unicode line and paragraph separators) and runs
/// of white space become ONE space; quotes, parentheses and square brackets are
/// removed (they would reshape the `name (desc, amount unit)` request); then the
/// text is trimmed and cut at [max] characters.
String _clean(String s, int max) {
  var t = s
      .replaceAll(RegExp(r'["\x27‘’“”()\[\]]'), '')
      // zero-width and bidi control characters (U+200B-200F, 202A-202E, 2060,
      // 2066-2069, FEFF) carry no food name and hide text from the reader
      .replaceAll(RegExp('[\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF]'), '')
      .replaceAll(RegExp(r'[\x00-\x1F\x7F-\x9F\s]+'), ' ')
      .trim();
  if (t.length > max) {
    var end = max;
    // never cut between the two halves of a surrogate pair
    final last = t.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    t = t.substring(0, end).trimRight();
  }
  return t;
}

/// True when [name] still has text after the request cleaning (a name made only
/// of brackets, quotes or invisible characters would send an empty food name and
/// bill a call for an invented answer).
bool estimateNameUsable(String name) => _clean(name, 80).isNotEmpty;

/// The text sent as `food_text_analysis`: `"<name> (<desc>, <amount> <unit>)"`,
/// with `", about <N> kcal"` appended when the user already has calories above 0
/// ([knownCalories], per serving), so the model returns macros consistent with
/// that number. [unit] is exactly `g` or `ml` (anything else reads `g`); no
/// conversion between them.
String estimateRequestText({
  required String name,
  required String servingDesc,
  required double amount,
  required String unit,
  double? knownCalories,
}) {
  final n = _clean(name, 80);
  var d = _clean(servingDesc, 40);
  if (d.isEmpty) d = '1 serving';
  final u = unit == 'ml' ? 'ml' : 'g';
  final base = '$n ($d, ${_fmt(amount)} $u)';
  if (knownCalories != null && knownCalories.isFinite && knownCalories > 0) {
    return '$base, about ${_fmt(knownCalories)} kcal';
  }
  return base;
}

const Map<String, String> _itemKeys = {
  'calories': 'calories',
  'protein': 'protein',
  'carbs': 'carbs',
  'fat': 'fat',
  'fiber': 'fiber',
};

/// What the call's reply says, as an estimate for one serving of [amount], or
/// null when there is nothing usable (see the plan, E1):
///
/// * [data] is a Map or a JSON String of one; `items` must be a list;
/// * a field is the SUM over `items` when EVERY item carries a finite number
///   >= 0 for it, else null (a non-map item, a string number, a missing or null
///   key poisons that field, never counts as 0);
/// * calories must sum to a finite number that is above 0 after rounding, and its
///   per-100 equivalent must be inside the sheet's calorie limits, else the whole
///   result is null; a macro or fiber outside its per-100 limit is null for that
///   field; if the known macros sum above 105 g per 100 or their energy
///   (`4p + 4c + 9f`) exceeds 1.4 x the calories per 100, ALL the macros are
///   dropped (set-level checks; one-sided, so alcohol is safe). Fiber is NOT
///   checked against carbs (IFCT lists available carbs separately).
///
/// All clamps run before rounding; nothing is rounded from a non-finite value.
CustomFoodEstimate? parseEstimate(Object? data, {required double amount}) {
  if (!amount.isFinite ||
      amount < kCustomFoodServingMin ||
      amount > kCustomFoodServingMax) {
    return null;
  }
  Object? root = data;
  if (root is String) {
    try {
      root = jsonDecode(root);
    } catch (_) {
      return null;
    }
  }
  if (root is! Map) return null;
  final items = root['items'];
  if (items is! List || items.isEmpty) return null;

  final sums = <String, double?>{for (final f in _itemKeys.keys) f: 0.0};
  for (final item in items) {
    for (final f in _itemKeys.keys) {
      if (sums[f] == null) continue;
      final v = item is Map ? item[_itemKeys[f]] : null;
      if (v is num && v.isFinite && v >= 0) {
        sums[f] = sums[f]! + v.toDouble();
      } else {
        sums[f] = null;
      }
    }
  }

  // Per-serving sums above the typed maximum are unusable (clamp BEFORE rounding).
  for (final f in _itemKeys.keys) {
    final s = sums[f];
    if (s != null && (!s.isFinite || s > kCustomFoodTypedMax)) sums[f] = null;
  }
  double? r(String f) => sums[f] == null ? null : _round1(sums[f]!);
  double per100(double perServing) => perServing * 100 / amount;

  final kcal = r('calories');
  if (kcal == null || kcal <= 0) return null;
  final kcal100 = per100(kcal);
  if (kcal100 < kCustomFoodCaloriesPer100Min ||
      kcal100 > kCustomFoodCaloriesPer100Max) {
    return null;
  }

  double? macro(String f) {
    final v = r(f);
    if (v == null) return null;
    final p = per100(v);
    return (p < 0 || p > kCustomFoodMacroPer100Max) ? null : v;
  }

  var protein = macro('protein');
  var carbs = macro('carbs');
  var fat = macro('fat');
  final p100 = protein == null ? 0.0 : per100(protein);
  final c100 = carbs == null ? 0.0 : per100(carbs);
  final f100 = fat == null ? 0.0 : per100(fat);
  final anyMacro = protein != null || carbs != null || fat != null;
  if (anyMacro &&
      (p100 + c100 + f100 > 105 ||
          4 * p100 + 4 * c100 + 9 * f100 > 1.4 * kcal100)) {
    protein = null;
    carbs = null;
    fat = null;
  }

  var fiber = r('fiber');
  if (fiber != null && per100(fiber) > kCustomFoodFiberPer100Max) fiber = null;

  return CustomFoodEstimate(
    amount: amount,
    calories: kcal,
    protein: protein,
    carbs: carbs,
    fat: fat,
    fiber: fiber,
  );
}

/// Whether the AI's macros may be filled next to calories the user already has.
/// Compared in PER-100 space (a weight changed during the call cannot cause a
/// false mismatch): with no known calories (null or <= 0) the answer is yes;
/// otherwise yes while the AI's calories are within 25 % of the known ones,
/// measured AGAINST THE KNOWN NUMBER; a macro set computed for other calories
/// would be inconsistent.
bool shouldFillMacros({
  required double? knownCaloriesPer100,
  required double aiCaloriesPer100,
}) {
  final k = knownCaloriesPer100;
  if (k == null || !k.isFinite || k <= 0) return true;
  if (!aiCaloriesPer100.isFinite) return false;
  return (aiCaloriesPer100 - k).abs() / k <= 0.25;
}
