import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/providers/home_provider.dart' show restoreCompletedTickProvider;
import '../../profile/providers/proposal_decisions_provider.dart';
import '../services/usual_foods_for_plan.dart';
import 'diet_plan_provider.dart';

/// The foods of a diet plan that the user often eats, while the plans use them
/// (OI-783): what the plan marks and counts, a new one and a saved one alike.
/// The food type or the strategy may leave none, and a restore brings the log
/// back. A midnight while the screen is open counts at the next opening.
final usualPlanFoodsProvider = Provider.autoDispose<Set<String>>((ref) {
  ref.watch(proposalDecisionsProvider);
  ref.watch(restoreCompletedTickProvider);
  final plan = ref.watch(dietPlanRequestProvider);
  return usualFoodsForPlan(plan.foodType, plan.request);
});
