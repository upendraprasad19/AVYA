// OI-715: the Camera / Gallery options of the scan sheet with large system
// text on a 320-wide phone. One boot per file (test/helpers/real_screen_boot.dart).
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/widgets/scan_meal_section.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('scan_meal_large_text_');
  rig.install();

  testWidgets(
      'large text on a 320-wide phone: the camera and gallery options stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    late List<String> reports;
    await rig.boot(
      tester,
      home: const Scaffold(
          body: SingleChildScrollView(child: ScanMealSection())),
      profile: kPlanOnlyState.profile,
      size: const Size(320, 2400),
    );
    reports = await collectOverflows(() async {
      await tester.tap(find.text('TAKE PHOTO'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
    });
    final mine = reportsIn(reports, ['scan_meal_section.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    for (final w in ['Camera', 'Take a photo now', 'Gallery', 'Choose from photos']) {
      final f = find.text(w);
      expect(f, findsOneWidget, reason: '$w is still there');
      expect(tester.getBottomRight(f).dx, lessThanOrEqualTo(320), reason: w);
    }
    expect(textsPastTheEdge(tester), isEmpty);
  });
}
