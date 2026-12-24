// OI-715: rows that only the whole Profile screen draws, with large system text
// on a 320-wide phone: the FREE PLAN card, BODY STATS and its EDIT, the privacy
// dialog's two links; then (the same boot: one per file) the PRO line with
// CONFIRMING, MANAGE SUBSCRIPTION and the e-mail line of its support sheet.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('profile_subscription_large_text_');
  rig.install();

  setUp(() => setTestClockTo(kOneForecastNow));
  tearDown(resetTestClock);

  // every render-overflow report of the run (rows of other files included)
  final all = <String>[];
  Future<void> reach(WidgetTester tester, Finder f) async {
    all.addAll(await collectOverflows(() async {
      await tester.scrollUntilVisible(f, 300,
          scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tester.pump();
    }));
  }

  // every words that ends past the screen's edge, so one run names them all
  final past = <String>[];
  void inside(WidgetTester tester, String words) {
    final f = find.text(words);
    expect(f, findsWidgets, reason: '$words is still there');
    for (var i = 0; i < f.evaluate().length; i++) {
      final right = tester.getBottomRight(f.at(i)).dx;
      if (right > 320) past.add('$words ($right)');
    }
  }

  testWidgets(
      'large text on a 320-wide phone: the plan card, body stats, privacy links, PRO line and support sheet stay inside the screen (scale 1.6)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.6);
    final reports = all;
    reports.addAll(await collectOverflows(() async {
      await rig.boot(
        tester,
        home: const ProfileScreen(),
        profile: kPlanOnlyState.profile,
        size: const Size(320, 2400),
      );
    }));

    // the badges row under the profile's head
    inside(tester, 'BADGES');

    // free user: BODY STATS
    await reach(tester, find.text('BODY STATS'));
    inside(tester, 'BODY STATS');
    inside(tester, 'EDIT');

    // the privacy dialog's two links
    final privacy = find.text('Privacy & Permissions');
    await reach(tester, privacy);
    // the units control two rows above: both sides can be reached
    inside(tester, 'LBS/IN');
    inside(tester, 'KG/CM');
    reports.addAll(await collectOverflows(() async {
      await tester.tap(privacy);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
    }));
    inside(tester, 'Read our Privacy Policy');
    inside(tester, 'Terms of Service');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));

    // the plan card closes the list
    await reach(tester, find.text('FREE PLAN'));
    inside(tester, 'FREE PLAN');

    // the same user, now PRO with the payment still being confirmed
    unawaited(MigratedKey.write('isPro', true));
    unawaited(MigratedKey.write(
        'expiresAt', DateTime.now().add(const Duration(days: 20)).toIso8601String()));
    unawaited(MigratedKey.write('plan', 'monthly'));
    unawaited(MigratedKey.write('paymentInFlightOrder', <String, dynamic>{
      'order_id': 'order_x',
      'started_at': DateTime.now().toIso8601String(),
    }));
    await rig.settle(tester);
    final c = rig.containerOf(tester, find.byType(ProfileScreen));
    reports.addAll(await collectOverflows(() async {
      c.invalidate(subscriptionInfoProvider);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
    }));
    expect(c.read(subscriptionInfoProvider).isVerifying, isTrue,
        reason: 'the seeded state is a PRO user still being confirmed');
    await reach(tester, find.text('CONFIRMING'));
    inside(tester, 'CONFIRMING');
    inside(tester, 'MANAGE SUBSCRIPTION \u2192');

    // the support sheet behind MANAGE SUBSCRIPTION
    final manage = find.text('MANAGE SUBSCRIPTION \u2192');
    await reach(tester, manage);
    reports.addAll(await collectOverflows(() async {
      await tester.tap(manage);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
    }));
    final mail = find.textContaining('@icanbefitter.com');
    expect(mail, findsOneWidget);
    expect(tester.getBottomRight(mail).dx, lessThanOrEqualTo(320));

    // every file: the badges row, the units control and the seal of the plan
    // card stand on this screen too
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(past, isEmpty, reason: 'ends past the screen: ${past.join(', ')}');
  });
}
