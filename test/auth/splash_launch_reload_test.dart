// Scale phase 4a-2: the logo screen announces the full reload of `/restoring` before it starts `checkAndSync`, so that
// one waits instead of reading the same tables beside it, and takes the word back when it goes elsewhere.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/splash_boot_harness.dart';

void main() {
  late SplashBootHarness h;
  setUp(() => h = SplashBootHarness());

  Future<void> run(WidgetTester tester, Future<void> Function(GoRouter router) body, {void Function()? before}) async {
    await tester.runAsync(h.setUp);
    try {
      await tester.runAsync(h.signIn);
      before?.call();
      final router = buildSplashTestRouter(initialLocation: '/splash', calls: <String>[]);
      await tester.pumpWidget(ProviderScope(
        overrides: h.overrides,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await body(router);
    } finally {
      await tester.runAsync(h.tearDown);
    }
  }

  testWidgets('signed in: announced before checkAndSync, and still so on the way to /restoring', (tester) async {
    await run(tester, (router) async {
      expect(h.log.lines, contains('checkAndSync'));
      expect(h.sync.reloadAnnounced, isTrue);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(router), startsWith('/restoring'));
      expect(h.sync.launchReload.knows(kTestUserId), isTrue);
    });
  });

  testWidgets('a password recovery reloads nothing: not announced', (tester) async {
    await run(tester, (router) async {
      expect(h.log.lines, contains('checkAndSync'));
      expect(h.sync.reloadAnnounced, isFalse);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(router), isNot(startsWith('/restoring')));
    }, before: () => AppRouter.isPasswordRecovery = true);
  });

  testWidgets('it goes elsewhere after all: taken back', (tester) async {
    late SupabaseClient signedOut;
    await run(tester, (router) async {
      expect(h.sync.reloadAnnounced, isTrue);
      await tester.runAsync(() async => signedOut = SupabaseClient('http://127.0.0.1:1', 'stub-anon-key'));
      SupabaseService.clientOverrideForTest = signedOut;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(router), '/sign-in');
      expect(h.sync.launchReload.knows(kTestUserId), isFalse);
      await tester.runAsync(signedOut.dispose);
    });
  });
}
