// AS2b1 (OI-299), T5: the REAL Profile screen on real Hive with the REAL
// `captains-log` route object of the app's router. Flag OFF first: the three
// rows as on main, the route answers /profile, no provider is created. Then ON
// through the real writer: the row opens the screen.
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D7, D8.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/progress_review_flag.dart';
import 'package:icanbefitter/features/profile/widgets/profile_row.dart';

import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

/// The app's own route objects named [name], wherever they sit in the table.
List<GoRoute> _routesNamed(List<RouteBase> routes, String name) => [
      for (final r in routes) ...[
        if (r is GoRoute && r.name == name) r,
        ..._routesNamed(r.routes, name),
      ],
    ];

void main() {
  final rig = RealScreenBoot('captains_log_profile_');
  rig.install();

  test('only a stored true is ON (no Hive here: OFF)', () {
    expect(CaptainsLogFlag.enabled, isFalse);
  });

  testWidgets('OFF: three rows, no route, no provider; ON: the row opens the '
      'screen', (tester) async {
    final profile = _routesNamed(
        AppRouter.router.configuration.routes, 'profile').single;
    final route = _routesNamed(profile.routes, 'captainsLog').single;
    expect(route.path, 'captains-log');

    final router = GoRouter(initialLocation: '/profile', routes: [
      GoRoute(
        path: '/profile',
        builder: (_, _) => const ProfileScreen(),
        routes: [
          route,
          _routesNamed(profile.routes, 'progressReview').single,
        ],
      ),
    ]);
    addTearDown(router.dispose);
    await rig.boot(
      tester,
      home: Router.withConfig(config: router),
      profile: kPlanOnlyState.profile,
      healthRows: kPlanOnlyState.healthRows,
    );
    final ProviderContainer c =
        rig.containerOf(tester, find.byType(ProfileScreen));

    /// Title and bottom border of the rows in the Photos card.
    List<(String, bool)> rows() {
      final column = find
          .ancestor(of: find.text('Photos'), matching: find.byType(Column))
          .evaluate()
          .map((e) => find.byWidget(e.widget))
          .firstWhere((f) => find
              .descendant(of: f, matching: find.text('Predictions'))
              .evaluate()
              .isNotEmpty);
      return [
        for (final r in tester.widgetList<ProfileRow>(
            find.descendant(of: column, matching: find.byType(ProfileRow))))
          (r.title, r.showBorder),
      ];
    }

    const mainRows = [
      ('Predictions', true),
      ('Progress Comparison', true),
      ('Photos', false),
    ];

    Future<void> store(Object? value) async {
      final box = HiveService.instance.configBox;
      unawaited(
          value == null ? box.delete(kCaptainsLogFlag) : box.put(kCaptainsLogFlag, value));
      await rig.settle(tester);
      c.invalidate(userProfileProvider);
      await rig.settle(tester);
    }

    // ═══ OFF: absent, false, and values that are not a stored true ═══
    for (final value in [null, false, 'true', 1]) {
      await store(value);
      expect(CaptainsLogFlag.enabled, isFalse, reason: '$value');
      expect(rows(), mainRows, reason: '$value');
    }
    router.go('/profile/captains-log');
    await rig.settle(tester);
    expect(find.byType(CaptainsLogScreen), findsNothing);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/profile');
    expect(c.exists(captainsLogProvider), isFalse);

    // ═══ ON, through the one writer ═══
    unawaited(CaptainsLogFlag.debugSet(true));
    await rig.settle(tester);
    c.invalidate(userProfileProvider);
    await rig.settle(tester);
    expect(rows(), const [
      ('Predictions', true),
      ('Progress Comparison', true),
      ('Photos', true),
      ("Captain's Log", false),
    ]);
    expect(c.exists(captainsLogProvider), isFalse,
        reason: 'the row alone computes nothing');
    await tester.ensureVisible(find.text("Captain's Log"));
    await tester.pump();
    await tester.tap(find.text("Captain's Log"));
    await rig.settle(tester);
    expect(find.byType(CaptainsLogScreen), findsOneWidget);
    expect(c.exists(captainsLogProvider), isTrue);
    expect(find.text("WHAT'S COMING"), findsOneWidget); // nothing is stored
    expect(c.exists(goalForecastProvider), isTrue,
        reason: 'the weight entry reads the trend it carries');

    // ═══ AS6e-1d: the Progress Review needs both switches ═══
    router.go('/profile');
    await rig.settle(tester);
    for (final (log, review) in [
      (true, false), (false, true), (false, false), (true, true), //
    ]) {
      unawaited(CaptainsLogFlag.debugSet(log));
      unawaited(ProgressReviewFlag.debugSet(review));
      await rig.settle(tester);
      c.invalidate(userProfileProvider);
      await rig.settle(tester);
      expect(rows(), [
        ...mainRows.take(2),
        ('Photos', log),
        if (log && review) ('Progress Review', true),
        if (log) ("Captain's Log", false),
      ], reason: '$log $review');
      router.go('/profile/progress-review');
      await rig.settle(tester);
      expect(find.byType(ProgressReviewScreen),
          log && review ? findsOneWidget : findsNothing);
      if (!(log && review)) {
        expect(c.exists(progressReviewProvider), isFalse);
        expect(c.exists(progressReviewInputsProvider), isFalse);
      }
    }
    router.go('/profile');
    await rig.settle(tester);
    // The screen that is leaving has the same words in its bar.
    final row = find.descendant(
        of: find.byType(ProfileRow), matching: find.text('Progress Review'));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await rig.settle(tester);
    expect(find.byType(ProgressReviewScreen), findsOneWidget);

    // OFF again deletes the key.
    unawaited(CaptainsLogFlag.debugSet(false));
    await rig.settle(tester);
    expect(HiveService.instance.configBox.containsKey(kCaptainsLogFlag), isFalse);
  });

  test('one writer of the flag in lib/, and the only forecast reader of '
      'the Log is its provider',
      () {
    final writers = <String>[], reviewWriters = <String>[];
    final forecast = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      if (src.contains('CaptainsLogFlag.debugSet(')) writers.add(f.path);
      if (src.contains('ProgressReviewFlag.debugSet(')) reviewWriters.add(f.path);
      if (f.path.contains('captains_log') &&
          RegExp('goal_forecast|one_forecast').hasMatch(src)) {
        forecast.add(f.path);
      }
    }
    expect(writers, ['lib/features/dev/dev_panel_screen.dart']);
    expect(reviewWriters, writers);
    expect(forecast,
        ['lib/features/profile/providers/captains_log_provider.dart']);
  });
}
