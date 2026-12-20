// AS1b3 (OI-711), T6c: the REAL NutritionScreen on real Hive, with the real
// `goalForecastProvider`. Switch OFF: the calorie card's legacy projection
// line. Then the switch is turned ON the way the dev panel does it (the real
// `OneForecastFlag.debugSet`, then its profile invalidate), without a new boot:
// the ONE forecast sentence.
//
// One custom food is seeded. When this file was written the empty YOUR FOODS
// line was a `Row` of three texts that overflowed in the test font, and on a
// 320 dp phone; OI-714 (diagnose 4d9a2f) made it wrap, so the seed is no
// longer needed for that and stays only as this test's fixture.
// Plan docs/plans/athlete-state-as1b3.md.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_screen.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('one_forecast_nutrition_');
  rig.install();

  setUp(() {
    expect(OneForecastFlag.debugOverride, isNull);
    setTestClockTo(kOneForecastNow);
  });
  tearDown(resetTestClock);

  // The legacy line counts from the PROFILE weight (80 to 70: 25 weeks) and
  // prints the device clock's date with no year, so it is matched as a
  // pattern and never compared with the forecast's date.
  final legacy = find.textContaining(
      RegExp(r'^On track to hit 70kg by [A-Z][a-z]{2} \d{1,2} \(~25 wks\)$'));

  testWidgets('the calorie card: the legacy line with the switch off, the ONE '
      'forecast sentence once it is turned on', (tester) async {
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

    // ── OFF ─────────────────────────────────────────────────────────────
    expect(tester.takeException(), isNull);
    expect(find.text('Home dal'), findsOneWidget,
        reason: 'the harness premise: the chip list, not the empty row');
    expect(legacy, findsOneWidget);
    expect(find.text(s.sentence), findsNothing);
    expect(c.exists(goalForecastProvider), isFalse);

    // ── ON, through the real writer and the toggle's profile invalidate ──
    unawaited(OneForecastFlag.debugSet(true));
    await rig.settle(tester);
    expect(OneForecastFlag.enabled, isTrue);
    expect(legacy, findsOneWidget,
        reason: 'nothing has rebuilt the screen yet');
    // Of the toggle's two invalidates the profile's is the one this screen
    // follows (it watches the profile); the weigh-ins' one is proven on the
    // Home card (test/profile/one_forecast_sites_test.dart).
    c.invalidate(userProfileProvider);
    await rig.settle(tester);

    // Finding the sentence is also the proof that the forecast arm did not
    // throw (the tab would show its error state instead).
    expect(find.text(s.sentence), findsOneWidget);
    expect(legacy, findsNothing);
    expect(find.textContaining('On track to hit'), findsNothing);
    expect(c.exists(goalForecastProvider), isTrue);
    expect(tester.takeException(), isNull);

    // Leave the shared config box as it was found.
    unawaited(OneForecastFlag.debugSet(false));
    await rig.settle(tester);
    expect(OneForecastFlag.enabled, isFalse);
  });
}
