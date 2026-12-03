// OI-563: the pure decider behind the splash's late-tail session guard, its
// kill-switch getter, and the source shape the behavioural cases rely on
// (decider called once, before the first session step, wrapping through
// `pruneOld`, with OneSignal outside). Companion of
// `splash_late_tail_session_guard_test.dart` (the behaviour).
//
// Run: flutter test test/auth/splash_late_tail_decider_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

String _src() => File('lib/features/auth/screens/splash_screen.dart')
    .readAsStringSync()
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  // First in the file on purpose: with no Hive initialised in this isolate the
  // getter's `configBox` read throws, and an unreadable box must leave the fix ON.
  test('an unreadable configBox leaves the guard enabled', () {
    expect(SplashScreen.lateTailGuardEnabled, isTrue);
  });

  test('the decider matches its truth table on all 24 rows', () {
    for (final enabled in [true, false]) {
      for (final mounted in [true, false]) {
        for (final routed in <bool?>[null, true, false]) {
          for (final ownerOpen in [true, false]) {
            // Skip only when the fix is on, no owner is open, and the splash
            // either routed away from the gate or never routed and is gone.
            final skip = enabled &&
                !ownerOpen &&
                (routed == false || (routed == null && !mounted));
            expect(
              SplashScreen.lateTailMayOpenSession(
                enabled: enabled,
                mounted: mounted,
                routedToGate: routed,
                ownerOpen: ownerOpen,
              ),
              !skip,
              reason: 'enabled=$enabled mounted=$mounted routed=$routed '
                  'ownerOpen=$ownerOpen',
            );
          }
        }
      }
    }
  });

  test('named rows: routed away skips even while mounted still reads true; '
      'never-routed and mounted runs', () {
    expect(
        SplashScreen.lateTailMayOpenSession(
            enabled: true, mounted: true, routedToGate: false, ownerOpen: false),
        isFalse);
    expect(
        SplashScreen.lateTailMayOpenSession(
            enabled: true, mounted: true, routedToGate: null, ownerOpen: false),
        isTrue);
    expect(
        SplashScreen.lateTailMayOpenSession(
            enabled: true, mounted: false, routedToGate: true, ownerOpen: false),
        isTrue);
  });

  group('source shape (presence only; the behaviour is the other file)', () {
    test('the decider is called exactly once, before the first session step',
        () {
      final src = _src();
      expect(RegExp(r'lateTailMayOpenSession\(').allMatches(src).length, 2,
          reason: 'the definition and the single call');
      final call = src.indexOf('lateTailMayOpenSession(',
          src.indexOf('Future<void> _runDeferredInit()'));
      final push = src.indexOf('.pushSnapshot()');
      expect(call, greaterThan(0));
      expect(push, greaterThan(call));
      expect(src.indexOf('if (mayOpenSession) {'), inInclusiveRange(call, push));
    });

    test('the guarded block runs through pruneOld; OneSignal stays outside it',
        () {
      final src = _src();
      expect(
          RegExp(r'MessageLimitNotifier\.pruneOld\(\)\);\s*\}\s*\}\s*if \(!kIsWeb')
              .hasMatch(src),
          isTrue);
      expect(src.indexOf('OneSignal.initialize'),
          greaterThan(src.indexOf('MessageLimitNotifier.pruneOld')));
    });

    test('the enabled argument honours the old kill switch and the new one',
        () {
      expect(
          RegExp(r'enabled:\s*!_lateInitDisabled\s*&&\s*SplashScreen\.lateTailGuardEnabled')
              .hasMatch(_src()),
          isTrue);
    });

    test('_navigateNext records the destination once and keeps its pinned calls',
        () {
      final src = _src();
      expect(RegExp(r'_routedToGate\s*=\s*').allMatches(src).length, 1);
      expect(RegExp(r"startsWith\('/restoring'\)").hasMatch(src), isTrue);
    });
  });
}
