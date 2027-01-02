// OI-540 (plan oi540-signed-out-rollover, diagnose
// 2026-12-02-signed-out-rollover-d5f1c8; recurrence of b2e9d3): Firebase and
// Crashlytics are initialised only off the web (main.dart), so
// `FirebaseCrashlytics.instance` throws on web. b2e9d3 fixed main() only, by a
// source-grep of main.dart. Five more uses sat outside main.dart behind
// `!kDebugMode` alone; one printed `Crashlytics clear failed` on every web
// sign-out. One predicate now guards every site, and the SET of sites is
// derived from the tree, never listed by hand.
//
// PRESENCE-ONLY by nature (`kIsWeb` is a compile-time constant a VM test
// cannot flip, and `kDebugMode` is true under `flutter test`, so the
// Crashlytics leg never runs in a VM): T7 is the pure truth table, T8 the
// derived sweep, T10 the bind site's async error sink. main.dart stays pinned
// by `crashlytics_web_guard_test.dart` (T9: not duplicated here).
//
// Run: flutter test test/contracts/crashlytics_guard_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/crashlytics_guard.dart';

/// Comment-stripped so a comment naming a symbol cannot satisfy an assertion
/// about the CODE (precedent: signout_unbinds_sdk_identity_test.dart `_strip`).
String _strip(String src) {
  var s = src.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  s = s
      .split('\n')
      .map((line) {
        final m = RegExp(r'(?<!:)//').firstMatch(line);
        return m == null ? line : line.substring(0, m.start);
      })
      .join('\n');
  return s;
}

/// How many characters before a `FirebaseCrashlytics.instance` use the guard
/// token must appear. The widest real distance is error_telemetry.dart's guard
/// to its second use (about 430 comment-stripped characters).
const _window = 600;

/// Files outside main.dart that may import the Crashlytics package. A file not
/// in this set that imports it fails T8, so an alias cannot hide a use.
const _knownImporters = <String>{
  'lib/app.dart',
  'lib/core/services/error_telemetry.dart',
  'lib/features/auth/providers/auth_provider.dart',
  'lib/main.dart',
};

void main() {
  group('crashlyticsEnabled (T7, truth table)', () {
    test('only a non-web, non-debug build has Crashlytics', () {
      expect(crashlyticsEnabled(isWeb: false, isDebug: false), isTrue,
          reason: 'a release phone build');
      expect(crashlyticsEnabled(isWeb: true, isDebug: false), isFalse,
          reason: 'web has no Crashlytics binding (the OI-540 throw)');
      expect(crashlyticsEnabled(isWeb: false, isDebug: true), isFalse,
          reason: 'debug builds never report');
      expect(crashlyticsEnabled(isWeb: true, isDebug: true), isFalse);
    });

    test('the zero-argument getter follows this VM (not web, debug)', () {
      // kIsWeb is false and kDebugMode is true under flutter test.
      expect(crashlyticsAvailable, isFalse);
    });
  });

  group('the getter feeds the real build constants (T7c, presence-only)', () {
    test('crashlyticsAvailable passes kIsWeb and kDebugMode', () {
      // kIsWeb is false in a VM, so a getter that hard-codes isWeb: false is
      // indistinguishable by behaviour here; pin the body instead.
      final src = _strip(File('lib/core/utils/crashlytics_guard.dart')
          .readAsStringSync());
      expect(
          RegExp(r'bool get crashlyticsAvailable\s*=>\s*crashlyticsEnabled\(\s*'
                  r'isWeb:\s*kIsWeb,\s*isDebug:\s*kDebugMode\s*,?\s*\);')
              .hasMatch(src),
          isTrue,
          reason: 'the getter must read the compile-time web and debug '
              'constants; a hard-coded argument turns the guard off on web '
              '(or on) with every VM test still green');
    });
  });

  group('every FirebaseCrashlytics.instance use is guarded (T8, derived)', () {
    final uses = <String, List<String>>{};
    final importers = <String>{};

    setUpAll(() {
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final path = f.path.replaceAll('\\', '/');
        final src = _strip(f.readAsStringSync());
        if (src.contains('package:firebase_crashlytics')) importers.add(path);
        if (path == 'lib/main.dart') continue; // pinned by the b2e9d3 test
        var from = 0;
        while (true) {
          final i = src.indexOf('FirebaseCrashlytics.instance', from);
          if (i < 0) break;
          final start = i < _window ? 0 : i - _window;
          uses.putIfAbsent(path, () => []).add(src.substring(start, i));
          from = i + 1;
        }
      }
    });

    test('each use has `if (crashlyticsAvailable)` within $_window characters before it',
        () {
      expect(uses, isNotEmpty, reason: 'the sweep found no use at all');
      for (final entry in uses.entries) {
        for (final before in entry.value) {
          // The token must be the CONDITION of an if (B-pass seat 2): a
          // neighbouring `final a = crashlyticsAvailable;` is near, not a guard.
          expect(
              RegExp(r'if\s*\(\s*crashlyticsAvailable\s*\)').hasMatch(before),
              isTrue,
              reason: '${entry.key}: a FirebaseCrashlytics.instance use with '
                  'no `if (crashlyticsAvailable)` before it throws on web '
                  '(b2e9d3 / OI-540). A guard spelled !kDebugMode alone is the '
                  'defect.');
        }
      }
    });

    test('the number of sites is the six known ones', () {
      final count = uses.values.fold<int>(0, (a, l) => a + l.length);
      expect(count, 6,
          reason: 'app.dart 1, auth_provider.dart 2 (unbind + bind), '
              'error_telemetry.dart 3 (breadcrumb, setCustomKey leg, '
              'recordError). A new '
              'site must be guarded and counted here on purpose.');
    });

    test('only the known files import firebase_crashlytics', () {
      expect(importers, _knownImporters,
          reason: 'a new importer can alias the instance past the sweep');
    });
  });

  group('the bind site has an async error sink (T10)', () {
    test('setUserIdentifier(user id) carries a catchError', () {
      final src = _strip(
          File('lib/features/auth/providers/auth_provider.dart')
              .readAsStringSync());
      final i = RegExp(r'FirebaseCrashlytics\.instance\s*\.setUserIdentifier\(\s*user\.id')
          .firstMatch(src)
          ?.start ??
          -1;
      expect(i, greaterThan(0),
          reason: 'the bind site (identifier = first 8 chars of the uid)');
      final after = src.substring(i, i + 400);
      expect(after, contains('.catchError('),
          reason: 'unawaited(...) inside a synchronous try/catch: an ASYNC '
              'rejection would reach the zone handler unhandled');
    });
  });
}
