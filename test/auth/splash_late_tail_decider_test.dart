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

    test('every session-opening step sits INSIDE the guarded block, none outside',
        () {
      // The behavioural cases see only the steps that log; two real openers
      // are silent (the resync migrator and rank evaluation), `drain` and
      // `pruneOld` open nothing but belong to the block, so a step hoisted
      // above the `if` must fail HERE (OI-563 B-pass: mutants M15 / M16).
      final src = _src();
      final from = src.indexOf('Future<void> _runDeferredInit()');
      final to = src.indexOf('Future<void> _autoGenerateNextPhaseForPro()');
      expect(from, greaterThan(0));
      expect(to, greaterThan(from));
      final body = src.substring(from, to);
      final open = body.indexOf('if (mayOpenSession) {');
      expect(open, greaterThan(0));
      var depth = 0;
      var close = -1;
      for (var i = body.indexOf('{', open); i < body.length; i++) {
        if (body[i] == '{') depth++;
        if (body[i] == '}') {
          depth--;
          if (depth == 0) {
            close = i;
            break;
          }
        }
      }
      expect(close, greaterThan(open), reason: 'the block closes');
      final inside = body.substring(open, close);
      final outside = body.substring(0, open) + body.substring(close);
      const steps = <String>[
        '.pushSnapshot()',
        'ScheduledWorkoutsResyncMigrator.runIfNeeded()',
        '.checkAndSync()',
        'RankService.instance.evaluateAndPromote()',
        'evaluateEntitlementAtBoot()',
        '.refreshFromSupabase()',
        '_autoGenerateNextPhaseForPro()',
        'SyncQueue.instance.drain()',
        'MessageLimitNotifier.pruneOld()',
      ];
      for (final s in steps) {
        expect(inside, contains(s), reason: '$s is inside the guarded block');
        expect(outside, isNot(contains(s)),
            reason: '$s must not also run outside the guard');
      }
      // The mirror: steps that open no session stay OUTSIDE it, so a parked
      // user keeps them (B-pass seat C, mutant X4: the health sync moved inside
      // the block reddened nothing).
      const stay = <String>[
        'seedIfNeeded()',
        'HealthSyncService.instance.syncToHive()',
        'OneSignal.initialize(',
        'NotificationInboxService.instance.init()',
      ];
      for (final s in stay) {
        expect(outside, contains(s), reason: '$s stays outside the guard');
        expect(inside, isNot(contains(s)),
            reason: '$s must not move into the guarded block');
      }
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
