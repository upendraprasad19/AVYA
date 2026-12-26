// OI-715: the Profile tab with large system text on a 320-wide phone. One boot
// per file (test/helpers/real_screen_boot.dart), so the rows that only the whole
// screen draws are held here: YOUR JOURNEY and the week it is in.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('profile_large_text_');
  rig.install();

  setUp(() => setTestClockTo(kOneForecastNow));
  tearDown(resetTestClock);

  testWidgets(
      'large text on a 320-wide phone: YOUR JOURNEY and its week stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await rig.boot(
        tester,
        home: const ProfileScreen(),
        profile: kPlanOnlyState.profile,
        size: const Size(320, 2400),
      );
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    final title = find.text('YOUR JOURNEY');
    expect(title, findsOneWidget);
    expect(tester.getBottomRight(title).dx, lessThanOrEqualTo(320));
    // In the wide font of the tests the title and its week do not fit on one
    // line: the week is below. (In the app's font they do, at this size.)
    final week = find.textContaining(RegExp(r'^(WEEK \d+ OF \d+|H\d+)'));
    expect(week, findsWidgets);
    expect(tester.getTopLeft(week.first).dy,
        greaterThanOrEqualTo(tester.getBottomRight(title).dy - 0.5));
    expect(tester.getBottomRight(week.first).dx, lessThanOrEqualTo(320));
  });
}
