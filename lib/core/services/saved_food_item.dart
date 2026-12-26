// Programme step 7 (docs/plans/saved-food-values.md): what an AI-parsed item says
// about the user's saved food it was resolved against.
//
// The server (`supabase/functions/_shared/saved_foods.ts`) is the ONLY producer
// of `saved_food_id`, `quantity_g` and `unknown` on an item. A model can also
// emit stray keys, so the app accepts `quantity_g` and `unknown` ONLY when the
// item carries a non-empty `saved_food_id` string (a second guard behind the
// server's own stripping). Every other item keeps today's reading: the 100 g
// sentinel and no marker.

import 'logged_unknown_rules.dart';

/// The resolved-food facts of one parsed item.
class SavedFoodExtras {
  /// The grams (ml) the item stands for, or null (= the 100.0 sentinel).
  final double? quantityG;

  /// The macros the saved food has no value for (canonical order), empty for none.
  final List<String> unknown;

  const SavedFoodExtras({this.quantityG, this.unknown = const []});

  static const none = SavedFoodExtras();
}

/// The server limit on a resolved item's grams (`MAX_GRAMS` in `saved_foods.ts`).
const double kSavedFoodMaxGrams = 10000;

/// The extras of a parsed item map ([item] is one entry of the reply's `items`,
/// the AI tab's or the coach's). Total: never throws, a wrong-typed value reads
/// as absent.
SavedFoodExtras savedFoodExtrasOf(Object? item) {
  if (item is! Map) return SavedFoodExtras.none;
  final id = item['saved_food_id'];
  if (id is! String || id.trim().isEmpty) return SavedFoodExtras.none;
  final q = item['quantity_g'];
  final grams = (q is num && q.isFinite && q > 0 && q <= kSavedFoodMaxGrams)
      ? q.toDouble()
      : null;
  return SavedFoodExtras(
    quantityG: grams,
    unknown: normalizeUnknownFields(item['unknown']),
  );
}
