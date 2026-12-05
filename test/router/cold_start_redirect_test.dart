// OI-545 (diagnose in docs/diagnoses/): the pure decision of the router's
// cold-start redirect, and the two kill-switch getters' fail direction.
//
// Run: flutter test test/router/cold_start_redirect_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

import '../helpers/hive_test_setup.dart';

String? _decide(
  String loc, {
  bool hiveReady = true,
  bool initStarted = false,
  bool enabled = true,
}) =>
    AppRouter.coldStartRedirectFor(
      matchedLocation: loc,
      hiveReady: hiveReady,
      initStarted: initStarted,
      enabled: enabled,
    );

void main() {
  // The first getter case runs BEFORE any Hive set-up: HiveService's
  // `_initialized` flag is never un-marked inside an isolate, and with no box
  // `configBox` throws, which must read as "fix enabled".
  group('kill-switch getters (no Hive yet)', () {
    test('both are ENABLED when the box cannot be read', () {
      expect(AppRouter.coldStartViaSplashEnabled, isTrue);
      expect(SplashScreen.splashContainerReadsEnabled, isTrue);
    });
  });

  group('coldStartRedirectFor, not started', () {
    const inner = [
      '/home',
      '/train',
      '/restoring',
      '/sign-in',
      '/onboarding/goal',
      '',
      '/',
      '/access_token=x&type=recovery',
    ];
    for (final loc in inner) {
      test('"$loc" goes to the splash', () {
        expect(_decide(loc), '/splash');
      });
    }

    test('/admin keeps its destination through next', () {
      expect(_decide('/admin'), '/splash?next=%2Fadmin');
    });
  });

  group('coldStartRedirectFor, nothing to do', () {
    const locs = ['/home', '/restoring', '/sign-in', '/admin', '', '/'];
    for (final loc in locs) {
      test('"$loc": null once the start was asked for', () {
        expect(_decide(loc, initStarted: true), isNull);
      });
      test('"$loc": null with the kill switch engaged', () {
        expect(_decide(loc, enabled: false), isNull);
      });
      test('"$loc": null before Hive is ready', () {
        expect(_decide(loc, hiveReady: false), isNull);
      });
    }
  });

  group('call site (source pins; a VM cannot un-mark Hive)', () {
    final src = File('lib/core/router/app_router.dart').readAsStringSync();
    final start = src.indexOf('static String? _authRedirect(');
    final body = src.substring(start, src.indexOf('static bool get _signOutGuardEnabled'));

    test('the cold-start call is fed the live Hive and start state', () {
      expect(
          RegExp(r'hiveReady:\s*HiveService\.instance\.isInitialized,').hasMatch(body),
          isTrue,
          reason: 'a constant here would redirect before Hive exists');
      expect(
          RegExp(r'initStarted:\s*SupabaseService\.instance\.initStarted,').hasMatch(body),
          isTrue,
          reason: 'initStarted (sticky), never isInitialized');
      expect(
          RegExp(r'matchedLocation:\s*state\.matchedLocation,').hasMatch(body),
          isTrue);
      expect(RegExp(r'enabled:\s*coldStartViaSplashEnabled,').hasMatch(body),
          isTrue);
    });

    test('the exempt returns come BEFORE the cold-start call, /restoring after',
        () {
      int at(String needle) => body.indexOf(needle);
      final call = at('final coldStart = coldStartRedirectFor(');
      expect(call, greaterThan(-1));
      // A missing needle is -1, which is "less than" the call: assert the
      // needle EXISTS before comparing, or a retyped line passes vacuously.
      for (final needle in const [
        'if (isOnSplash) return null;',
        'if (isOnReset) return null;',
        'if (isOnConfirm) return null;',
      ]) {
        expect(at(needle), greaterThan(-1), reason: 'needle missing: $needle');
        expect(at(needle), lessThan(call), reason: needle);
      }
      expect(at('if (isOnRestoring) return null;'), greaterThan(call),
          reason: 'a cold /restoring has the same bug as /home');
    });
  });

  group('kill-switch getters (Hive open)', () {
    late Directory tempDir;

    setUpAll(() async {
      tempDir = await setUpHiveForTests();
    });
    tearDownAll(() async {
      await tearDownHiveForTests(tempDir);
    });

    test('enabled unless the key is a stored true', () async {
      final box = HiveService.instance.configBox;
      expect(AppRouter.coldStartViaSplashEnabled, isTrue);
      expect(SplashScreen.splashContainerReadsEnabled, isTrue);
      await box.put('disable_cold_start_via_splash', true);
      await box.put('disable_splash_container_reads', true);
      expect(AppRouter.coldStartViaSplashEnabled, isFalse);
      expect(SplashScreen.splashContainerReadsEnabled, isFalse);
      await box.put('disable_cold_start_via_splash', false);
      await box.put('disable_splash_container_reads', 'yes');
      expect(AppRouter.coldStartViaSplashEnabled, isTrue,
          reason: 'only a stored true engages the switch');
      expect(SplashScreen.splashContainerReadsEnabled, isTrue);
      await box.delete('disable_cold_start_via_splash');
      await box.delete('disable_splash_container_reads');
    });
  });
}
