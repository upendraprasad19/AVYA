// The Weekly Report's row on the REAL Profile screen, with the callbacks the
// screen gives it: the first full report is free and is remembered, the next
// tap asks for PRO. A row alone (weekly_report_row_opens_test.dart) cannot see
// either.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

class _ThreeWeeks extends UsageWeeksNotifier {
  @override
  int build() => 3;
}

void main() {
  final rig = RealScreenBoot('weekly_report_row_');
  rig.install();

  testWidgets('one full report is free and remembered, the next tap asks for PRO',
      (tester) async {
    final router = GoRouter(initialLocation: '/profile', routes: [
      GoRoute(
        path: '/profile',
        builder: (_, _) => const ProfileScreen(),
        routes: [
          GoRoute(
              path: 'reports',
              builder: (_, _) => const Scaffold(body: Text('THE FULL REPORT'))),
        ],
      ),
    ]);
    addTearDown(router.dispose);
    await rig.boot(
      tester,
      home: ProviderScope(
        overrides: [usageWeeksProvider.overrideWith(_ThreeWeeks.new)],
        child: Router.withConfig(config: router),
      ),
      profile: kPlanOnlyState.profile,
      healthRows: kPlanOnlyState.healthRows,
    );
    bool remembered() =>
        MigratedKey.readWithDefault<bool>('first_report_viewed', false);
    final report = find.text('THE FULL REPORT');

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f);
      await rig.settle(tester);
      await tester.pump(const Duration(seconds: 1));
    }

    expect(remembered(), isFalse);
    await tap(find.text('Weekly Report'));
    expect(remembered(), isFalse, reason: 'opening the row is not a report');
    await tap(find.text('VIEW FULL REPORT'));
    expect(report, findsOneWidget);
    expect(remembered(), isTrue);

    router.go('/profile');
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('VIEW FULL REPORT'), findsNothing);
    await tap(find.text('UPGRADE FOR REPORTS'));
    expect(report, findsNothing);
    expect(find.byType(PaywallSheet), findsOneWidget);
  });
}
