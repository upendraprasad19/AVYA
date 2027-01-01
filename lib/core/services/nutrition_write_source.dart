import 'logged_amount_rules.dart';
import 'logged_unknown_rules.dart';

/// Origin of a `NutritionWriteService.logMeal` call. Determines which
/// usage counter (if any) increments after a successful write.
///
/// Free, unlimited sources (manualSearch / barcode / savedMealRelog /
/// mealRelog / prelog) do NOT increment any counter. AI/vision sources do.
enum NutritionWriteSource {
  /// Add-from-search row in the Log Food sheet.
  manualSearch,

  /// "Describe what you ate" AI text mode in Log Food sheet.
  aiText,

  /// Photo-of-plate scan flow (`_ScanResultEditor.save`).
  scan,

  /// Grocery cart audit save flow.
  cart,

  /// Barcode lookup save flow.
  barcode,

  /// Re-log of a saved meal template from SAVED MEALS tab.
  savedMealRelog,

  /// LOG AGAIN TODAY on a past day's meal.
  mealRelog,

  /// AI coach `logMealByText` tool dispatch (server-confirmed text).
  aiCoachTool,

  /// AI coach `prelog` tool dispatch (planned-meal stash).
  prelog,
}

/// Input model shared by every `logMeal` callsite. Fields mirror the
/// per-item shape persisted in the `items[]` array of an `nlog_*` Hive
/// row AND each `nutrition_log_items` cloud row.
///
/// `quantityG` is grams of food consumed; macros are absolute totals
/// for that quantity (NOT per-100g — Atwater 4/4/9 is a fallback only
/// when calories is 0 in payload).
class FoodItem {
  /// Programme step 6d-i (OI-587): the macros of this item the user never
  /// entered (`kLoggedUnknownFields`, canonical order), carried with the item so
  /// every copier keeps them. Empty for every item that is not an own food with a
  /// blank value; `toMap` writes the key only when non-empty. The numbers
  /// themselves stay 0 (the day total counts the unknown as 0 by design).
  final List<String> unknown;

  /// The amount in words as the AI gave it ("2 rotis"), or null. A label: no
  /// total and no key reads it ([cleanAmountText], docs/plans/food-amount-text.md).
  final String? amountText;

  final String name;
  final double quantityG;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;

  const FoodItem({
    required this.name,
    required this.quantityG,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    this.unknown = const [],
    this.amountText,
  });

  /// Atwater-fallback kcal for cases where AI returned 0 in `calories`.
  double get kcalWithFallback =>
      calories > 0 ? calories : (4 * protein) + (4 * carbs) + (9 * fat);

  Map<String, dynamic> toMap() => {
        'name': name,
        'quantity_g': quantityG,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'fiber': fiber,
        if (unknown.isNotEmpty) kItemUnknownKey: normalizeUnknownFields(unknown),
        kItemAmountKey: ?cleanAmountText(amountText),
      };

  factory FoodItem.fromMap(Map<String, dynamic> m) => FoodItem(
        name: (m['name'] ?? '') as String,
        quantityG: ((m['quantity_g'] ?? 0) as num).toDouble(),
        calories: ((m['calories'] ?? 0) as num).toDouble(),
        protein: ((m['protein'] ?? 0) as num).toDouble(),
        carbs: ((m['carbs'] ?? 0) as num).toDouble(),
        fat: ((m['fat'] ?? 0) as num).toDouble(),
        fiber: ((m['fiber'] ?? 0) as num).toDouble(),
        unknown: normalizeUnknownFields(m[kItemUnknownKey]),
        amountText: cleanAmountText(m[kItemAmountKey]),
      );
}

/// [raw] (one member of a stored `items[]`) as a food, or null when it cannot
/// be read: not a Map, a value of the wrong type, or a number that is not
/// finite. Never throws.
FoodItem? readFoodItem(Object? raw) {
  if (raw is! Map) return null;
  try {
    final f = FoodItem.fromMap(Map<String, dynamic>.from(raw));
    final numbers = [f.quantityG, f.calories, f.protein, f.carbs, f.fat, f.fiber];
    return numbers.every((n) => n.isFinite) ? f : null;
  } catch (_) {
    return null;
  }
}

/// Whether a logged row can be logged again (meals by day): it has foods and
/// EVERY one of them reads. One bad food and a copy would hold the full total
/// with a food missing, so the row is refused.
bool canRelog(Map row) {
  final items = row['items'];
  return items is List &&
      items.isNotEmpty &&
      items.every((e) => readFoodItem(e) != null);
}

/// The item a tap on a recent entry logs again: the stored item as it is,
/// except a 0 g item (an old coach write) takes the 100 g sentinel the other
/// AI writers use, so the copy shows a portion and edits like them.
FoodItem relogItem(FoodItem stored) => stored.quantityG > 0
    ? stored
    : FoodItem(
        name: stored.name,
        quantityG: 100.0,
        calories: stored.calories,
        protein: stored.protein,
        carbs: stored.carbs,
        fat: stored.fat,
        fiber: stored.fiber,
        // Programme step 6d-i: the 100 g sentinel copy keeps what the stored
        // item remembers as unknown.
        unknown: stored.unknown,
        amountText: stored.amountText,
      );
