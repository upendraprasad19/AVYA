// OI-542 (diagnose in docs/diagnoses/): a splash start slower than the 12 s
// ceiling navigates away (the widget unmounts) while `_runDeferredInit` keeps
// running. Its later steps must still run, through the provider container
// captured before the first await; a `ref` of an unmounted widget throws.
//
// The REAL splash runs in a private GoRouter with a /sign-in stub. The
// Supabase start is a seam held open past 12 s and then released; the services
// are fakes that append one line per CALL to one shared log.
//
// Run: flutter test test/auth/splash_late_init_container_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

import '../helpers/splash_boot_harness.dart';

void main() {
  late SplashBootHarness h;

  setUp(() => h = SplashBootHarness());

  Future<void> run(
    WidgetTester tester,
    Future<void> Function(Completer<void> hold, GoRouter router) body, {
    Future<void> Function()? afterSetUp,
  }) async {
    await tester.runAsync(h.setUp);
    try {
      if (afterSetUp != null) await tester.runAsync(afterSetUp);
      final hold = Completer<void>();
      SupabaseService.initializerForTest = () => hold.future;
      final calls = <String>[];
      final router =
          buildSplashTestRouter(initialLocation: '/splash', calls: calls);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await body(hold, router);
    } finally {
      await tester.runAsync(h.tearDown);
    }
  }

  testWidgets('A. after the 12 s ceiling every later step still runs, once, '
      'in order, and the user is on /sign-in', (tester) async {
    await run(tester, (hold, router) async {
      // The start is held: the 12 s ceiling fires and the splash navigates.
      await tester.pump(const Duration(seconds: 13));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SplashScreen), findsNothing,
          reason: 'the splash has unmounted (the precondition of the bug)');
      expect(h.log.lines, isEmpty,
          reason: 'nothing ran while the start was held');
      expect(locationOf(router), '/sign-in');

      // The start finally answers; the rest of `_runDeferredInit` runs on.
      hold.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(h.log.lines, [
        'seedIfNeeded',
        'pushSnapshot',
        'checkAndSync',
        'evaluateEntitlementAtBoot',
        'refreshFromSupabase',
        'advance:isPro',
      ], reason: 'each late step ran once through the container, in the same '
          'order as on a fast start');
      expect(locationOf(router), '/sign-in',
          reason: 'the late tail does not move the user');
    });
  });

  testWidgets('B. kill switch engaged: the old ref reads, so nothing runs '
      'after the unmount', (tester) async {
    await run(
      tester,
      (hold, router) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        hold.complete();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        expect(h.log.lines, isEmpty,
            reason: 'the old behaviour: the first ref.read on the dead widget '
                'throws and the rest of the init is skipped');
      },
      afterSetUp: () => HiveService.instance.configBox
          .put('disable_splash_container_reads', true),
    );
  });

  // B-pass (OI-542): a release build prints nothing, so the chain's only
  // error sink must also reach telemetry or a throw in the tail is silent.
  test('the deferred-init error sink records to telemetry, not only a print',
      () {
    final src = File('lib/features/auth/screens/splash_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');
    expect(
        RegExp(r"catchError\(\(err, stack\) \{[^}]*"
                r"ErrorTelemetry\.recordNonFatal\(err, stack,\s*"
                r"reason: 'splash_deferred_init'\)")
            .hasMatch(src),
        isTrue);
  });
}
