// AS2b1 (OI-299), T5: the REAL Profile screen on real Hive with the REAL
// `captains-log` route object of the app's router: the row is the first of the
// REPORTS card, computes nothing, and opens the screen.
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D7, D8.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_screen.dart';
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

  testWidgets('the first row opens the screen, and computes nothing before; the '
      'Weekly Report stands below it, closed', (tester) async {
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
          // The review's address until 2026-12-28.
          for (final r in profile.routes.whereType<GoRoute>())
            if (r.path.startsWith('progress-review')) r,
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

    /// Title and bottom border of the rows in the REPORTS card.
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

    expect(rows(), const [
      ("Captain's Log", true),
      ('Weekly Report', true),
      ('Predictions', true),
      ('Progress Comparison', true),
      ('Photos', false),
    ]);
    expect(
        [
          for (final r
              in tester.widgetList<ProfileRow>(find.byType(ProfileRow)))
            if (r.title == 'Progress Review') r.subtitle,
        ],
        isEmpty,
        reason: 'the review is a row of the log, not of REPORTS');
    expect(
        [
          c.exists(captainsLogProvider),
          c.exists(progressReviewProvider),
          c.exists(progressReviewInputsProvider),
        ],
        everyElement(isFalse),
        reason: 'the rows alone compute nothing');
    await tester.ensureVisible(find.text("Captain's Log"));
    await tester.pump();
    await tester.tap(find.text("Captain's Log"));
    await rig.settle(tester);
    expect(find.byType(CaptainsLogScreen), findsOneWidget);
    expect(c.exists(captainsLogProvider), isTrue);
    expect(find.text("WHAT'S COMING"), findsOneWidget); // nothing is stored
    expect(c.exists(goalForecastProvider), isTrue,
        reason: 'the weight entry reads the trend it carries');

    // ═══ AS6e-1d: the Progress Review's row, in the log since 2026-12-28 ═══
    expect(find.text('Your last four weeks, written up'), findsOneWidget);
    final row = find.descendant(
        of: find.byType(ProfileRow), matching: find.text('Progress Review'));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await rig.settle(tester);
    expect(find.byType(ProgressReviewScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('progress_review_back')));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 1)); // the page that leaves
    expect(find.byType(ProgressReviewScreen), findsNothing);
    expect(find.byType(CaptainsLogScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('captains_log_back')));
    await rig.settle(tester);
    await tester.pump(const Duration(seconds: 1)); // the page that leaves
    expect(find.byType(CaptainsLogScreen), findsNothing);

    // A reload or a bookmark of the old address.
    for (final page in ['progress-review', 'progress-review/all']) {
      router.go('/profile/$page');
      await rig.settle(tester);
      expect(router.state.uri.path, '/profile/captains-log/$page');
    }
  });

  test('no trace of the retired switches in lib/, and the only forecast reader '
      'of the Log is its provider', () {
    final retired = <String>[];
    final forecast = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      if (RegExp('CaptainsLogFlag|enable_captains_log|ProgressReviewFlag|'
              'enable_progress_review')
          .hasMatch(src)) {
        retired.add(f.path);
      }
      if (f.path.contains('captains_log') &&
          RegExp('goal_forecast|one_forecast').hasMatch(src)) {
        forecast.add(f.path);
      }
    }
    expect(retired, isEmpty);
    expect(forecast,
        ['lib/features/profile/providers/captains_log_provider.dart']);
  });
}
