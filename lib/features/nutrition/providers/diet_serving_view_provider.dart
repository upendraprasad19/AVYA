// lib/features/nutrition/providers/diet_serving_view_provider.dart
//
// OI-517 (docs/plans/diet-grams-toggle.md section 3): the reactive form of the
// profile key `diet_serving_view`. A profile write rebuilds it through
// [userProfileProvider] (a trigger only); a RESTORE writes Hive without
// touching that provider's state, so the restore tick rebuilds it and the
// value is read from Hive, never from the possibly stale state (the same
// contract as `dietSupplementsInputsProvider`). Key absent = Portions.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show customFoodServingUnit;
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import '../services/diet_serving_label.dart';

/// The user's current Portions / Grams choice.
final dietServingViewProvider = Provider<DietServingView>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
  // A raw box read throws there; serve the empty value, and the token
  // flipping back re-runs this with the real data.
  if (token == '<anon>') return DietServingView.fromStorage(null);
  ref.watch(restoreCompletedTickProvider);
  ref.watch(userProfileProvider
      .select((p) => p['diet_serving_view'])); // trigger only
  final p = UserRepository.instance.getProfile() ?? const <String, dynamic>{};
  return DietServingView.fromStorage(p['diet_serving_view']);
});

/// The text a plan row shows for one serving in [view]: Portions returns the
/// description unchanged; Grams adds the weight (ml for an audited liquid).
String servingLabelFor(
        String foodId, String desc, double grams, DietServingView view) =>
    servingLabel(desc, grams, view,
        isLiquid: view == DietServingView.grams && isLiquidFood(foodId));

/// True when the food row [foodId] is measured in ml (`weight_unit: "ml"`): an
/// audited library liquid or, since step 6b, a custom food the user measured
/// in ml (`FoodRepository.getById` falls back to own foods).
/// Total: a missing id (a retired id in an old saved plan), a custom food in
/// grams or the protein shake's synthetic id all read as grams. Local Hive read
/// only.
bool isLiquidFood(String foodId) {
  if (foodId.isEmpty) return false;
  try {
    final row = FoodRepository.instance.getById(foodId);
    // The ONE unit rule (programme step 6e part 2b): a missing row is grams.
    return row != null && customFoodServingUnit(row) == 'ml';
  } catch (_) {
    return false;
  }
}
