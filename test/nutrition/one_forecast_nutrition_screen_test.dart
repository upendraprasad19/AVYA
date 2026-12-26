// OI-711: the REAL NutritionScreen on real Hive, with the real
// `goalForecastProvider`: the calorie card prints the ONE forecast sentence.
//
// One custom food is seeded. When this file was written the empty YOUR FOODS
// line was a `Row` of three texts that overflowed in the test font, and on a
// 320 dp phone; OI-714 (diagnose 4d9a2f) made it wrap, so the seed is no
// longer needed for that and stays only as this test's fixture.
// Plan docs/plans/flip-one-forecast.md.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_screen.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('one_forecast_nutrition_');
  rig.install();

  setUp(() => setTestClockTo(kOneForecastNow));
  tearDown(resetTestClock);

  testWidgets('the calorie card prints the ONE forecast sentence, and follows '
      'the profile', (tester) async {
    final s = kPlanOnlyState;
    await rig.boot(
      tester,
      home: const NutritionScreen(),
      profile: s.profile,
      healthRows: s.healthRows,
      customRows: const {
        'custom_food_one': {
          'id': 'one',
          'name': 'Home dal',
          'type': 'food',
          'calories': 120,
          'protein': 7,
          'carbs': 18,
          'fat': 2,
          'standard_serving_g': 150,
          'standard_serving_desc': '1 bowl',
          'created_at': '2026-06-01T00:00:00.000Z',
        },
      },
      size: const Size(360, 9000),
    );
    final c = rig.containerOf(tester, find.byType(NutritionScreen));

    expect(tester.takeException(), isNull);
    expect(find.text('Home dal'), findsOneWidget,
        reason: 'the harness premise: the chip list, not the empty row');
    expect(find.text(s.sentence), findsOneWidget);
    expect(find.textContaining('On track to hit'), findsNothing);
    expect(c.exists(goalForecastProvider), isTrue);

    // No goal and no target: no line, and no gap where it stood.
    await rig.seedState(tester, profile: {
      ...s.profile,
      'primary_goal': null,
      'target_weight_kg': null,
    }, healthRows: s.healthRows);
    c.invalidate(userProfileProvider);
    await rig.settle(tester);
    expect(c.read(goalForecastProvider)?.sentence, isNull);
    expect(find.text(s.sentence), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
