// A tap on the bottom bar shows the tab's first screen, without losing anything
// (plan docs/plans/tab-bar-home.md).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/router/tab_reset.dart';

Future<bool?>? sheetResult;
bool sheetDone = false;
bool dirty = false;
bool saving = false;

void main() {
  late GoRouter router;
  final keys = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];

  Widget root(BuildContext context) => Scaffold(
        body: Column(children: [
          TextButton(
              onPressed: () => context.go('/a/view'),
              child: const Text('go view')),
          TextButton(
              onPressed: () => context.push('/a/view'),
              child: const Text('push view')),
          TextButton(
              onPressed: () => context.go('/a/form'),
              child: const Text('go form')),
          TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const ViewOnlyRoute(
                      child: Scaffold(body: Text('viewer'))))),
              child: const Text('open viewer')),
          TextButton(
              onPressed: () {
                sheetDone = false;
                sheetResult = showModalBottomSheet<bool>(
                    context: context,
                    builder: (_) =>
                        const SizedBox(height: 100, child: Text('question')));
                sheetResult!.then((_) => sheetDone = true);
              },
              child: const Text('ask')),
        ]),
      );

  Future<void> boot(WidgetTester tester) async {
    dirty = false;
    saving = false;
    sheetDone = false;
    final taps = TabTapHandler(keys);
    router = GoRouter(initialLocation: '/a', routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: Row(children: [
            for (var i = 0; i < 2; i++)
              TextButton(
                  onPressed: () => taps.onSelected(context, shell, i),
                  child: Text('tab$i')),
          ]),
        ),
        branches: [
          StatefulShellBranch(navigatorKey: keys[0], routes: [
            GoRoute(path: '/a', builder: (c, s) => root(c), routes: [
              GoRoute(
                  path: 'view',
                  builder: (c, s) => const ViewOnlyRoute(
                      child: Scaffold(body: Text('view page')))),
              GoRoute(
                  path: 'form',
                  builder: (c, s) => UnsavedChanges(
                      isUnsaved: () => dirty,
                      isSaving: () => saving,
                      child: const Scaffold(body: Text('form page')))),
            ]),
          ]),
          StatefulShellBranch(navigatorKey: keys[1], routes: [
            GoRoute(
                path: '/b',
                builder: (c, s) => const Scaffold(body: Text('tab b'))),
          ]),
        ],
      ),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  String location() => router.routerDelegate.currentConfiguration.uri.path;

  for (final open in const ['go view', 'push view']) {
    for (final leave in const ['switch', 're-tap']) {
      testWidgets('$open, $leave: first screen, and it opens again',
          (tester) async {
        await boot(tester);
        await tap(tester, open);
        expect(find.text('view page'), findsOneWidget);
        if (leave == 'switch') await tap(tester, 'tab1');
        await tap(tester, 'tab0');
        expect(find.text('view page'), findsNothing);
        expect(location(), '/a');
        // The button still works, and closing the page throws nothing.
        await tap(tester, open);
        expect(find.text('view page'), findsOneWidget);
        keys[0].currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.text('view page'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a viewer pushed on the tab is closed by a re-tap and a switch',
      (tester) async {
    await boot(tester);
    await tap(tester, 'open viewer');
    await tap(tester, 'tab0');
    expect(find.text('viewer'), findsNothing);
    await tap(tester, 'open viewer');
    await tap(tester, 'tab1');
    await tap(tester, 'tab0');
    expect(find.text('viewer'), findsNothing);
  });

  testWidgets('an unmarked sheet is never dismissed by the bar', (tester) async {
    await boot(tester);
    await tap(tester, 'ask');
    await tap(tester, 'tab1');
    await tap(tester, 'tab0');
    expect(find.text('question'), findsOneWidget);
    expect(sheetDone, isFalse);
    await tap(tester, 'tab0');
    expect(find.text('question'), findsOneWidget);
    expect(sheetDone, isFalse);
  });

  testWidgets('a changed form is kept on a switch and asked about on a re-tap',
      (tester) async {
    await boot(tester);
    await tap(tester, 'go form');
    dirty = true;
    await tap(tester, 'tab1');
    await tap(tester, 'tab0');
    expect(find.text('form page'), findsOneWidget);
    await tap(tester, 'tab0');
    await tap(tester, 'Keep editing');
    expect(find.text('form page'), findsOneWidget);
    await tap(tester, 'tab0');
    await tap(tester, 'Discard');
    expect(find.text('form page'), findsNothing);
    expect(location(), '/a');
  });

  testWidgets('an unchanged form leaves on a re-tap without a question',
      (tester) async {
    await boot(tester);
    await tap(tester, 'go form');
    await tap(tester, 'tab0');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('form page'), findsNothing);
  });

  testWidgets('two quick taps close nothing on the tab left behind',
      (tester) async {
    await boot(tester);
    await tap(tester, 'go view');
    await tap(tester, 'tab1');
    await tester.tap(find.text('tab0'));
    await tester.tap(find.text('tab1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tap(tester, 'tab0');
    expect(tester.takeException(), isNull);
    expect(location(), '/a');
    await tap(tester, 'go view');
    expect(find.text('view page'), findsOneWidget);
  });

  test('the screens marked view-only (presence)', () {
    final marked = <String, int>{
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('tab_reset.dart')))
        if (f.readAsStringSync().contains('ViewOnlyRoute('))
          f.path.replaceAll('\\', '/').split('/').last:
              'ViewOnlyRoute('.allMatches(f.readAsStringSync()).length,
    };
    expect(marked, {
      'app_router.dart': 13,
      'badges_grid.dart': 1,
      'chat_bubble.dart': 1,
      'day_detail_sheet.dart': 1,
      'exercise_plate_sheet.dart': 1,
      'goal_reached_slot.dart': 1,
      'history_day_sheet.dart': 1,
      'home_weight_trend_card.dart': 1,
      'pace_detail_sheet.dart': 1,
      'phase_roadmap_screen.dart': 1,
      'photo_timeline_viewer.dart': 1,
      'pr_snapshot.dart': 1,
      'pr_trend_sheet.dart': 1,
      'profile_content.dart': 1,
      'profile_identity.dart': 1,
      'progress_comparison_screen.dart': 2,
      'rank_service_record_sheet.dart': 1,
      'slim_achievements_card.dart': 1,
      'streak_explainer_sheet.dart': 1,
    });
  });

  testWidgets('while a form is saving, a tap on its tab does nothing',
      (tester) async {
    await boot(tester);
    await tap(tester, 'go form');
    dirty = true;
    saving = true;
    await tap(tester, 'tab0');
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('form page'), findsOneWidget);
  });

  test('the app gives tab i the navigator the handler looks at', () {
    final shell = AppRouter.router.configuration.routes
        .whereType<StatefulShellRoute>()
        .single;
    expect([for (final b in shell.branches) b.navigatorKey],
        AppRouter.tabNavigatorKeys);
    expect(
        File('lib/core/router/app_router.dart').readAsStringSync(),
        contains('_tabTaps.onSelected(context, navigationShell, index)'));
  });

  testWidgets('web history: switching tabs adds no entry for the closed page',
      (tester) async {
    final reports = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation, (call) async {
      if (call.method == 'routeInformationUpdated') {
        final a = call.arguments as Map;
        reports.add('${Uri.parse(a['uri'] as String).path} ${a['replace']}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.navigation, null));
    await boot(tester);
    await tap(tester, 'go view');
    await tap(tester, 'tab1');
    reports.clear();
    await tap(tester, 'tab0');
    expect(reports, ['/a/view false', '/a true'],
        reason: 'the closed page\'s entry is replaced, not left behind');
  });
}
