// The REAL profile form on a phone-sized screen: each asked spot is in view.
// closes-diagnose: b6e2d4
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/edit_profile_screen.dart';
import 'package:icanbefitter/shared/widgets/landing_anchor.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('edit_profile_spot_');
  rig.install();

  testWidgets('every spot of the form lands in view, the body fat one first',
      (tester) async {
    // Asked before the form exists, as a tap does.
    LandingRequest.instance.ask(Spot.bodyFat);
    await rig.boot(
      tester,
      home: const EditProfileScreen(),
      profile: kPlanOnlyState.profile,
      size: const Size(390, 800),
    );
    await tester.pumpAndSettle();

    void inView(String spot) {
      final r = tester.getRect(find.byWidgetPredicate(
          (w) => w is LandingAnchor && w.spot == spot));
      expect(r.top >= 0 && r.bottom <= 800, isTrue, reason: '$spot: $r');
    }

    // The real form says it is open, and whether something on it is unsaved.
    expect(openProfileForms, hasLength(1));
    expect(openProfileForms.single.worthKeeping(), isFalse);

    inView(Spot.bodyFat);
    for (final spot in [
      Spot.dateOfBirth,
      Spot.height,
      Spot.weight,
      Spot.targetWeight,
      Spot.pace,
      Spot.sessionLength,
      Spot.physiqueFocus,
      Spot.injuries,
      Spot.bodyFat,
    ]) {
      LandingRequest.instance.ask(spot);
      await tester.pumpAndSettle();
      inView(spot);
    }

    await tester.enterText(find.byType(EditableText).first, 'Somebody Else');
    await tester.pumpAndSettle();
    expect(openProfileForms.single.worthKeeping(), isTrue);

    // The profile changes elsewhere: the form's other fields are now old.
    await tester.runAsync(() => HiveService.instance.userBox.put('profile',
        <String, dynamic>{...kPlanOnlyState.profile, 'city': 'Elsewhere'}));
    ProviderScope.containerOf(tester.element(find.byType(EditProfileScreen)))
        .invalidate(userProfileProvider);
    await rig.settle(tester);
    expect(openProfileForms.single.worthKeeping(), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(openProfileForms, isEmpty);
  });
}
