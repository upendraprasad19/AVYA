// OI-545 (diagnose in docs/diagnoses/): a web load or refresh on an inner
// address must start Supabase (through the splash) BEFORE the router decides
// "signed out". The REAL `AppRouter.authRedirect` and the REAL `SplashScreen`
// run in a private GoRouter (stub pages for the rest), with the Supabase start
// replaced by a seam so no network is touched.
//
// Every case records the location after the FIRST frame (the splash must have
// been visited, which only the fix does) and after the splash finished (an
// unauthenticated VM ends on /sign-in). Cases 5 are guards: GREEN before the
// fix, proven by their mutants.
//
// Run: flutter test test/router/cold_start_redirect_behavioral_test.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

import '../helpers/splash_boot_harness.dart';

enum _Start { throwing, hung, completing }

class _Run {
  _Run(this.router, this.calls, this.seamCalls, this.firstLocation,
      this.splashVisible);
  final GoRouter router;
  final List<String> calls;
  final List<int> seamCalls;
  final String firstLocation;
  final bool splashVisible;
}

void main() {
  late SplashBootHarness h;

  setUp(() => h = SplashBootHarness());

  /// Runs [body] with the harness open and always closes it, inside the real
  /// async zone for the disk I/O.
  Future<void> withHarness(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    await tester.runAsync(h.setUp);
    try {
      await body();
    } finally {
      await tester.runAsync(h.tearDown);
    }
  }

  /// Mounts the router at [loc] with the start replaced by [start], returns the
  /// state after the first frame. Does not drain.
  Future<_Run> mount(
    WidgetTester tester,
    String loc,
    _Start start,
  ) async {
    final seamCalls = <int>[];
    SupabaseService.initializerForTest = switch (start) {
      _Start.throwing => () async {
          seamCalls.add(1);
          throw StateError('no network in a unit test');
        },
      _Start.hung => () {
          seamCalls.add(1);
          return Completer<void>().future;
        },
      _Start.completing => () async {
          seamCalls.add(1);
        },
    };
    final calls = <String>[];
    final router = buildSplashTestRouter(initialLocation: loc, calls: calls);
    await tester.pumpWidget(
      ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    return _Run(router, calls, seamCalls, locationOf(router),
        find.byType(SplashScreen).evaluate().isNotEmpty);
  }

  /// Lets the splash finish: its 3 s minimum, the 12 s ceiling, the 300 ms
  /// transition. The dot animation never settles, so pump by duration.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(seconds: 1));
  }

  const coldRows = <String>[
    '/home',
    '/train',
    '/restoring',
    '/sign-in',
    '/onboarding/goal',
  ];

  group('1-3. a cold load goes through the splash, then on', () {
    for (final loc in coldRows) {
      testWidgets('cold "$loc", start fails: splash first, then /sign-in',
          (tester) async {
        await withHarness(tester, () async {
          final run = await mount(tester, loc, _Start.throwing);

          expect(run.firstLocation, '/splash',
              reason: 'the splash must be visited so Supabase is asked to start');
          expect(run.splashVisible, isTrue);
          expect(run.seamCalls, hasLength(1), reason: 'the start was asked for');

          await drain(tester);
          expect(locationOf(run.router), '/sign-in',
              reason: 'unauthenticated after a failed start; and no loop');
          expect(run.seamCalls, hasLength(1),
              reason: 'asked once, never again');
        });
      });
    }
  });

  group('4. a start that never finishes', () {
    testWidgets('the 12 s ceiling lands on /sign-in, not stranded on the splash',
        (tester) async {
      await withHarness(tester, () async {
        final run = await mount(tester, '/home', _Start.hung);
        expect(run.firstLocation, '/splash');
        expect(run.seamCalls, hasLength(1));

        await drain(tester);

        expect(locationOf(run.router), '/sign-in');
        expect(find.byType(SplashScreen), findsNothing);
      });
    });
  });

  group('5. guards (green before the fix, proven by their mutants)', () {
    testWidgets('cold /reset stays on its screen and never asks for the start',
        (tester) async {
      await withHarness(tester, () async {
        final run = await mount(tester, '/reset', _Start.throwing);
        expect(run.firstLocation, '/reset');
        expect(run.seamCalls, isEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(locationOf(run.router), '/reset');
      });
    });

    testWidgets('cold /confirm keeps its token_hash and never asks for the start',
        (tester) async {
      await withHarness(tester, () async {
        final run =
            await mount(tester, '/confirm?token_hash=abc', _Start.throwing);
        expect(run.firstLocation, '/confirm?token_hash=abc');
        expect(run.seamCalls, isEmpty);
      });
    });

    testWidgets('kill switch engaged: today\'s /sign-in, no splash',
        (tester) async {
      await withHarness(tester, () async {
        await tester.runAsync(() => HiveService.instance.configBox
            .put('disable_cold_start_via_splash', true));
        final run = await mount(tester, '/home', _Start.throwing);
        expect(run.firstLocation, '/sign-in');
        expect(run.splashVisible, isFalse);
        expect(run.seamCalls, isEmpty);
      });
    });
  });

  group('6. /admin', () {
    testWidgets('web: the destination survives as /splash?next=%2Fadmin',
        (tester) async {
      await withHarness(tester, () async {
        AppRouter.debugIsWebForTests = true;
        final run = await mount(tester, '/admin', _Start.hung);
        expect(run.calls.first, '/admin');
        expect(run.calls, contains('/splash?next=%2Fadmin'));
        expect(run.firstLocation, '/splash?next=%2Fadmin');
        expect(run.seamCalls, hasLength(1));
        await drain(tester);
      });
    });

    testWidgets('native: /admin bounces to /home, then the splash',
        (tester) async {
      await withHarness(tester, () async {
        AppRouter.debugIsWebForTests = false;
        final run = await mount(tester, '/admin', _Start.hung);
        expect(run.calls.take(3), ['/admin', '/home', '/splash']);
        expect(run.firstLocation, '/splash');
        await drain(tester);
      });
    });
  });

  group('7. the password-recovery chain', () {
    testWidgets('an unrecognised recovery location goes through the splash '
        'and reaches /reset', (tester) async {
      await withHarness(tester, () async {
        AppRouter.isPasswordRecovery = true;
        final run = await mount(
            tester, '/access_token=x&type=recovery', _Start.completing);
        expect(run.firstLocation, '/splash');
        expect(run.seamCalls, hasLength(1));

        await drain(tester);

        expect(locationOf(run.router), '/reset',
            reason: 'recovery first: the splash sends it to the reset screen');
        // This case owns the splash's whole tail (the fakes ran it).
        expect(h.log.lines, containsAllInOrder([
          'seedIfNeeded',
          'pushSnapshot',
          'checkAndSync',
          'evaluateEntitlementAtBoot',
          'refreshFromSupabase',
        ]));
      });
    });
  });
}
