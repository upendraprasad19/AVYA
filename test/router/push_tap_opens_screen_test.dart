// First month 2b (docs/plans/2026-12-29-first-month-2b-tap-opens-screen.md): a tap on a push opens the screen it names.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/router/push_tap.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';

/// The app's five tabs with the screens the rules are about; `/sign-in` stands for everything before them.
GoRouter _router(String start) {
  GoRoute at(String path, [List<RouteBase> below = const []]) => GoRoute(
        path: path,
        builder: (_, state) => _Screen(state.matchedLocation),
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
        tab('/profile', [at('edit'), at('recap'), at('reports'), at('settings')]),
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
  /// As EditProfileScreen does (edit_profile_save_closed_screen_test.dart).
  bool get _isForm => widget.path == '/profile/edit';

  @override
  void initState() {
    super.initState();
    if (_isForm) PushTap.typing++;
  }

  @override
  void dispose() {
    if (_isForm) PushTap.typing--;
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

  Future<void> open(WidgetTester tester, String start,
      {FreeAiState ai = FreeAiState.open}) async {
    router = _router(start);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
        overrides: [freeAiStateProvider.overrideWithValue(ai)],
        child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Object? screen) async {
    PushTap.instance.tapped({'screen': screen});
    await tester.pumpAndSettle();
  }

  testWidgets('the free AI has ended: a push for the coach opens Home, the others as always',
      (tester) async {
    await open(tester, '/train', ai: FreeAiState.ended);
    await tap(tester, '/ai_coach');
    expect(here(), '/home');
    await tap(tester, '/profile/reports');
    expect(here(), '/profile/reports');
  });

  testWidgets('each name the server can send opens its screen', (tester) async {
    await open(tester, '/home');
    for (final MapEntry(key: name, value: (tab: _, :path)) in kPushScreens.entries) {
      router.go('/nutrition');
      await tester.pumpAndSettle();
      await tap(tester, name);
      expect(here(), path);
      expect(find.text(path), findsOneWidget);
    }
  });

  testWidgets('a tap that starts the app opens its screen once the tabs are there', (tester) async {
    PushTap.instance.tapped({'screen': '/ai_coach'});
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
      PushTap.instance.tapped({'screen': '/ai_coach'});
      PushTap.now = () => start.add(Duration(minutes: minutes, seconds: seconds));
      await open(tester, '/home');
      expect(here(), lands);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('an unknown or missing name, or one that is no text, opens nothing', (tester) async {
    await open(tester, '/nutrition');
    for (final screen in [null, '', '/nutrition', '/admin', '/dev', '/ai-coach', 'home', 7, <String>['/home']]) {
      await tap(tester, screen);
      expect(here(), '/nutrition', reason: '$screen');
    }
  });

  testWidgets('an unknown name does not take away a tap that waits', (tester) async {
    PushTap.instance
      ..tapped({'screen': '/ai_coach'})
      ..tapped({'screen': '/nowhere'});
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

  testWidgets('Edit Profile is never closed: however it was opened, a tap is then a touch on the tab', (tester) async {
    // By its path (Profile), or pushed over Home (the nudge card) or over a Profile screen (the progress review).
    for (final (from, pushed) in [('/profile/edit', false), ('/home', true), ('/profile/settings', true)]) {
      await open(tester, from);
      if (pushed) {
        unawaited(router.push('/profile/edit'));
        await tester.pumpAndSettle();
      }
      expect(PushTap.typing, 1, reason: from);
      _Screen.gone.clear();
      for (final screen in ['/profile', '/profile/reports', '/ai_coach', '/home', '/train', '/profile']) {
        await tap(tester, screen);
        expect(PushTap.typing, 1, reason: '$from: $screen');
      }
      expect(_Screen.gone, isEmpty, reason: from);
      await tap(tester, '/ai_coach');
      expect(find.text('/ai-coach'), findsOneWidget, reason: from);
      await tap(tester, pushed && from == '/home' ? '/home' : '/profile');
      expect(find.text('/profile/edit'), findsOneWidget, reason: 'and it leads back to the form ($from)');
      await tester.pumpWidget(const SizedBox());
      expect(PushTap.typing, 0);
    }
  });

  testWidgets('with no form open a tab opens at its screen, not as it was left', (tester) async {
    await open(tester, '/profile/settings');
    await tap(tester, '/home');
    await tap(tester, '/profile');
    expect(here(), '/profile');
  });

  testWidgets('a dialog that is open stays, with the screen behind it', (tester) async {
    await open(tester, '/home');
    unawaited(showDialog<void>(context: tester.element(find.text('/home')), builder: (_) => const Text('sure?')));
    await tester.pumpAndSettle();
    await tap(tester, '/ai_coach');
    expect(find.text('sure?'), findsOneWidget);
    expect(here(), '/ai-coach');
  });

  test('the app knows exactly the screens the server can send, and every target is a screen of the app', () {
    // The type every sender compiles against (Deno's type check runs over all functions in CI).
    final ts = File('supabase/functions/_shared/send_notification.ts').readAsStringSync();
    final union = RegExp(r'export type PushScreen = ([^;]+);').firstMatch(ts)!.group(1)!;
    expect(ts, contains('  screen?: PushScreen;'));
    expect(RegExp('"([^"]+)"').allMatches(union).map((m) => m.group(1)).toSet(), kPushScreens.keys.toSet());

    // The places: the same set, each with the screen it is on, which the app opens.
    final spots = RegExp(r'export type PushSpot = ([^;]+);').firstMatch(ts)!.group(1)!;
    expect(RegExp('"([^"]+)"').allMatches(spots).map((m) => m.group(1)).toSet(), kPushSpots.keys.toSet());
    expect(kPushScreens.keys, containsAll(kPushSpots.values));

    // The two senders with no test that runs them name theirs.
    for (final (fn, screen, spot) in [
      ('expiry-reminder', '/profile', 'subscription'),
      ('weekly-recap-ready', '/profile/reports', 'ai_report'),
    ]) {
      expect(File('supabase/functions/$fn/index.ts').readAsStringSync(),
          matches(RegExp('screen: "$screen",\\s+spot: "$spot",')), reason: fn);
      expect(kPushSpots[spot], screen);
    }

    final paths = <String>{};
    void walk(List<RouteBase> routes, String above) {
      for (final r in routes) {
        final path = r is GoRoute ? (r.path.startsWith('/') ? r.path : '$above/${r.path}') : above;
        if (r is GoRoute) paths.add(path);
        walk(r.routes, path);
      }
    }

    walk(AppRouter.router.configuration.routes, '');
    expect({for (final to in kPushScreens.values) to.path}.difference(paths), isEmpty);
    final shell = AppRouter.router.configuration.routes.whereType<StatefulShellRoute>().single;
    for (final to in kPushScreens.values) {
      expect(to.path, startsWith((shell.branches[to.tab].routes.single as GoRoute).path));
    }
  });

  test('the app wraps its tabs, and the click listener passes the screen on before it files the message', () {
    expect(File('lib/core/router/app_router.dart').readAsStringSync(), contains('return PushTapOpener('));
    final code = File('lib/features/profile/services/notification_inbox_service.dart').readAsStringSync();
    final listener = code.substring(code.indexOf('addClickListener((event)'));
    final passes = listener.indexOf(RegExp(r'PushTap\.instance\.tapped\(push\.additionalData,\s+id: push\.notificationId, text: push\.body\);'));
    expect(passes, greaterThan(0));
    expect(passes, lessThan(listener.indexOf('_ingestFromOsNotification(')));
  });
}
