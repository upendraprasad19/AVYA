// The REAL Reports screen on a phone-sized screen, opened fresh: the asked
// block is in view although it is built after the first frame.
// closes-diagnose: b6e2d4
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/features/profile/screens/reports_screen.dart';
import 'package:icanbefitter/shared/widgets/landing_anchor.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('reports_spot_');
  rig.install();

  testWidgets('the AI report and the weight trend land in view',
      (tester) async {
    LandingRequest.instance.ask(Spot.aiReport);
    await rig.boot(
      tester,
      home: const ReportsScreen(),
      profile: kPlanOnlyState.profile,
      size: const Size(390, 800),
    );
    await tester.pumpAndSettle();

    void inView(String spot) {
      final r = tester.getRect(find.byWidgetPredicate(
          (w) => w is LandingAnchor && w.spot == spot));
      expect(r.top >= 0 && r.top < 700, isTrue, reason: '$spot: $r');
    }

    inView(Spot.aiReport);
    LandingRequest.instance.ask(Spot.weightTrend);
    await tester.pumpAndSettle();
    inView(Spot.weightTrend);
  });
}
