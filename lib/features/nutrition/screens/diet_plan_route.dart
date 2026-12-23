// AS4b-2: the Diet Plan screen for its address (`diet_plan_address.dart`).

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../services/diet_plan_address.dart';
import 'diet_plan_screen.dart';

/// Another [kNewDietPlanParam] is another screen: one that is already open
/// behind another tab builds a new plan too.
Widget dietPlanRoute(BuildContext context, GoRouterState state) {
  final asked = state.uri.queryParameters[kNewDietPlanParam];
  return DietPlanScreen(
    key: asked == null ? null : ValueKey(asked),
    fresh: opensNewDietPlan(asked, DateTime.now()),
  );
}
