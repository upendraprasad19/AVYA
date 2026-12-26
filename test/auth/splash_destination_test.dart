// OI-545 (diagnose in docs/diagnoses/): where the splash sends the user once
// init is done, and how `/splash?next=%2Fadmin` reaches it.
//
// A VM cannot make `SupabaseService.isAuthenticated` true, so the decision is
// pinned as a pure table (`SplashScreen.destinationFor`), the route hop is
// resolved against the REAL route table without pumping the app (the
// `photos_hub_route_resolution_test.dart` technique), and the one call that
// feeds the table from the screen is a source presence pin
// (`presence_only` in the SoT registry, with that reason).
//
// Run: flutter test test/auth/splash_destination_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

RouteMatchBase _leafMatch(RouteMatchList list) {
  var leaf = list.matches.last;
  while (leaf is ShellRouteMatch) {
    leaf = leaf.matches.last;
  }
  return leaf;
}

void main() {
  group('SplashScreen.destinationFor', () {
    String go({
      bool recovery = false,
      bool authed = false,
      String? next,
    }) =>
        SplashScreen.destinationFor(
          isRecovery: recovery,
          isAuthenticated: authed,
          next: next,
        );

    test('password recovery first, and next never overrides it', () {
      expect(go(recovery: true), '/reset');
      expect(go(recovery: true, authed: true, next: '/admin'), '/reset');
    });

    test('signed out goes to sign-in whatever next says', () {
      expect(go(), '/sign-in');
      expect(go(next: '/admin'), '/sign-in');
    });

    test('signed in goes through the post-auth gate; only /admin is kept', () {
      expect(go(authed: true), '/restoring');
      expect(go(authed: true, next: '/admin'), '/restoring?next=%2Fadmin');
      expect(go(authed: true, next: '/home'), '/restoring');
      expect(go(authed: true, next: 'https://evil.example/'), '/restoring');
      expect(go(authed: true, next: '%2Fadmin'), '/restoring',
          reason: 'the allowlist is the exact decoded string');
      expect(go(authed: true, next: ''), '/restoring');
    });
  });

  group('the /splash route', () {
    testWidgets('hands the decoded next query parameter to the screen',
        (tester) async {
      final configuration = AppRouter.router.configuration;
      final match =
          configuration.findMatch(Uri.parse('/splash?next=%2Fadmin'));
      expect(match.isError, isFalse);
      final leaf = _leafMatch(match);
      final route = leaf.route as GoRoute;
      expect(route.name, 'splash');

      await tester.pumpWidget(const SizedBox.shrink());
      final context = tester.element(find.byType(SizedBox));
      final state = configuration.buildTopLevelGoRouterState(match);
      final page = route.pageBuilder!(context, state) as CustomTransitionPage;

      expect(page.child, isA<SplashScreen>());
      expect((page.child as SplashScreen).next, '/admin');
    });

    testWidgets('a bare /splash carries no next', (tester) async {
      final configuration = AppRouter.router.configuration;
      final match = configuration.findMatch(Uri.parse('/splash'));
      final route = _leafMatch(match).route as GoRoute;
      await tester.pumpWidget(const SizedBox.shrink());
      final context = tester.element(find.byType(SizedBox));
      final state = configuration.buildTopLevelGoRouterState(match);
      final page = route.pageBuilder!(context, state) as CustomTransitionPage;
      expect((page.child as SplashScreen).next, isNull);
    });
  });

  group('source presence pin (a VM cannot make isAuthenticated true)', () {
    final src =
        File('lib/features/auth/screens/splash_screen.dart').readAsStringSync();

    test('_navigateNext asks destinationFor with the live widget.next', () {
      final start = src.indexOf('void _navigateNext() {');
      expect(start, greaterThan(-1));
      final end = src.indexOf('@override', start);
      final body = src.substring(start, end);
      expect(body.contains('SplashScreen.destinationFor('), isTrue);
      expect(body.contains('next: widget.next'), isTrue,
          reason: 'read live: go_router reuses the State for a second '
              '/splash?next= (page key is the path)');
      expect(
          RegExp(r'isRecovery:\s*AppRouter\.isPasswordRecovery').hasMatch(body),
          isTrue);
      expect(
          RegExp(r'isAuthenticated:\s*SupabaseService\.instance\.isAuthenticated')
              .hasMatch(body),
          isTrue);
      expect(body.contains('context.go('), isTrue);
    });
  });
}
