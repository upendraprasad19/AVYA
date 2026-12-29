// First month 2b (docs/plans/2026-12-29-first-month-2b-tap-opens-screen.md): a tap on a push opens the screen it names.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/router/push_tap.dart';

/// The app's five tabs with the screens the rules are about; `/sign-in` stands for everything before them.
GoRouter _router(String start) {
  GoRoute at(String path, [List<RouteBase> below = const []]) => GoRoute(
        path: path,
        builder: (_, state) => _Screen(state.uri.path),
        routes: below,
      );
  StatefulShellBranch tab(String path, [List<RouteBase> below = const []]) =>
      StatefulShellBranch(routes: [at(path, below)]);
  return GoRouter(initialLocation: start, routes: [
    at('/sign-in'),
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => PushTapOpener(shell: shell, child: shell),
      branches: [
        tab('/home'),
        tab('/train', [at('active-workout')]),
        tab('/nutrition'),
        tab('/ai-coach'),
        tab('/profile', [at('edit'), at('reports'), at('settings')]),
      ],
    ),
  ]);
}

/// Names itself and says when it is thrown away.
class _Screen extends StatefulWidget {
  const _Screen(this.path);
  final String path;
  static final gone = <String>[];
  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  @override
  void dispose() {
    _Screen.gone.add(widget.path);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Text(widget.path));
}

void main() {
  late GoRouter router;
  String here() => router.routerDelegate.currentConfiguration.uri.path;

  setUp(() {
    _Screen.gone.clear();
    PushTap.instance.take();
    PushTap.now = DateTime.now;
  });

  Future<void> open(WidgetTester tester, String start) async {
    router = _router(start);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Object? screen) async {
    PushTap.instance.tapped(screen);
    await tester.pumpAndSettle();
  }

  testWidgets('each name the server can send opens its screen', (tester) async {
    await open(tester, '/home');
    for (final MapEntry(key: name, value: path) in kPushScreens.entries) {
      router.go(path == '/nutrition' ? '/home' : '/nutrition');
      await tester.pumpAndSettle();
      await tap(tester, name);
      expect(here(), path);
      expect(find.text(path), findsOneWidget);
    }
  });

  testWidgets('a tap that starts the app opens its screen once the tabs are there', (tester) async {
    PushTap.instance.tapped('/ai_coach');
    await open(tester, '/home');
    expect(here(), '/ai-coach');
  });

  testWidgets('signed out: the tap waits for the tabs, and is used once', (tester) async {
    await open(tester, '/sign-in');
    await tap(tester, '/profile/reports');
    expect(here(), '/sign-in');
    router.go('/home');
    await tester.pumpAndSettle();
    expect(here(), '/profile/reports');
    router.go('/sign-in');
    await tester.pumpAndSettle();
    router.go('/home');
    await tester.pumpAndSettle();
    expect(here(), '/home');
  });

  testWidgets('a tap is forgotten after ten minutes', (tester) async {
    final start = DateTime(2031, 3, 10, 7);
    for (final (minutes, seconds, lands) in [(9, 59, '/ai-coach'), (10, 0, '/home')]) {
      PushTap.now = () => start;
      PushTap.instance.tapped('/ai_coach');
      PushTap.now = () => start.add(Duration(minutes: minutes, seconds: seconds));
      await open(tester, '/home');
      expect(here(), lands);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an unknown or missing name, or one that is no text, opens nothing', (tester) async {
    await open(tester, '/nutrition');
    for (final screen in [null, '', '/admin', '/dev', '/ai-coach', 'home', 7, <String>['/home']]) {
      await tap(tester, screen);
      expect(here(), '/nutrition', reason: '$screen');
    }
  });

  testWidgets('an unknown name does not take away a tap that waits', (tester) async {
    PushTap.instance
      ..tapped('/ai_coach')
      ..tapped('/nowhere');
    await open(tester, '/home');
    expect(here(), '/ai-coach');
  });

  testWidgets('a running workout is never closed: from another tab it comes back, in front it stays', (tester) async {
    await open(tester, '/train/active-workout');
    await tap(tester, '/train');
    expect(here(), '/train/active-workout');
    await tap(tester, '/home');
    expect(here(), '/home');
    await tap(tester, '/train');
    expect(here(), '/train/active-workout');
    expect(_Screen.gone, isEmpty);
  });

  testWidgets('Edit Profile is not closed by a message for Profile; another tab opens over it', (tester) async {
    await open(tester, '/profile/edit');
    for (final screen in ['/profile', '/profile/reports']) {
      await tap(tester, screen);
      expect(here(), '/profile/edit');
    }
    await tap(tester, '/home');
    expect(here(), '/home');
    expect(_Screen.gone, isEmpty);
    router.go('/profile/settings');
    await tester.pumpAndSettle();
    await tap(tester, '/profile/reports');
    expect(here(), '/profile/reports');
  });

  testWidgets('a dialog that is open stays, with the screen behind it', (tester) async {
    await open(tester, '/home');
    unawaited(showDialog<void>(context: tester.element(find.text('/home')), builder: (_) => const Text('sure?')));
    await tester.pumpAndSettle();
    await tap(tester, '/ai_coach');
    expect(find.text('sure?'), findsOneWidget);
    expect(here(), '/ai-coach');
  });

  test('every screen an Edge Function sends is known, and every target is a screen of the app', () {
    final sent = <String>{};
    for (final f in Directory('supabase/functions').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.ts') || f.path.contains('_test.') || f.path.contains('.test.')) continue;
      final code = f.readAsStringSync();
      if (!RegExp(r'\bscreen\s*:|SCREEN|Screen\(').hasMatch(code)) continue;
      // Every quoted path on a line about a screen, and what a `...Screen()` helper returns.
      for (final line in code.split('\n')) {
        if (line.trimLeft().startsWith(RegExp(r'//|\*|/\*'))) continue;
        if (!RegExp(r'screen|return ', caseSensitive: false).hasMatch(line)) continue;
        sent.addAll(RegExp('"(/[a-z][a-z_/-]*)"').allMatches(line).map((m) => m.group(1)!));
      }
    }
    expect(sent, containsAll(['/home', '/train', '/ai_coach', '/profile', '/profile/reports']), reason: 'the scan works');
    expect(sent.difference(kPushScreens.keys.toSet()), isEmpty);

    final paths = <String>{};
    void walk(List<RouteBase> routes, String above) {
      for (final r in routes) {
        final path = r is GoRoute ? (r.path.startsWith('/') ? r.path : '$above/${r.path}') : above;
        if (r is GoRoute) paths.add(path);
        walk(r.routes, path);
      }
    }

    walk(AppRouter.router.configuration.routes, '');
    expect(kPushScreens.values.toSet().difference(paths), isEmpty);
    final shell = AppRouter.router.configuration.routes.whereType<StatefulShellRoute>().single;
    expect((shell.branches[PushTapOpener.trainBranch].routes.single as GoRoute).path, '/train');
  });

  test('the app wraps its tabs, and the click listener passes the screen on before it files the message', () {
    expect(File('lib/core/router/app_router.dart').readAsStringSync(), contains('return PushTapOpener('));
    final code = File('lib/features/profile/services/notification_inbox_service.dart').readAsStringSync();
    final listener = code.substring(code.indexOf('addClickListener((event)'));
    final passes = listener.indexOf("PushTap.instance.tapped(event.notification.additionalData?['screen']);");
    expect(passes, greaterThan(0));
    expect(passes, lessThan(listener.indexOf('_ingestFromOsNotification(')));
  });
}
