// OI-526 — web sign-out empties the per-user Hive boxes instead of deleting
// their databases, and a second tab that loses its sign-in reloads.
//
// Why: on web `Hive.deleteBoxFromDisk` is IndexedDB `deleteDatabase`, which
// waits for every other connection to close. With a second tab open, sign-out
// stopped at the first box until that tab was closed (reproduced on the live
// web app, 2026-11-30).
//
// WHAT A VM TEST CANNOT SEE: IndexedDB blocking, each tab's own in-memory
// boxes, the BroadcastChannel and a real page reload. Those come from the live
// two-tab run and a browser harness (see the diagnose doc).
//
// Run: flutter test test/contracts/hive_web_signout_wipe_behavioral_test.dart

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/cross_tab_sign_out.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/reload_url.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/dart_source_scan.dart';
import '../helpers/hive_test_setup.dart';

const _wipeReason = 'hive_user_session_web_wipe_box';

void main() {
  late Directory tempDir;
  late List<String> reported;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    reported = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reported.add(reason);
  });

  tearDown(() async {
    HiveUserSession.debugIsWebForTests = null;
    HiveUserSession.debugBeforeWebWipeClear = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    await tearDownHiveForTests(tempDir);
  });

  String nameOf(String root) =>
      HiveUserSession.namespacedBoxName(root, kTestUserId);

  // Hive lower-cases box names, in memory and on disk.
  File fileOf(String root) =>
      File('${tempDir.path}/${nameOf(root).toLowerCase()}.hive');

  Future<void> seedAll() async {
    for (final root in HiveUserSession.userScopedBoxRoots) {
      await Hive.box(nameOf(root)).put('row', 'value of $root');
      expect(fileOf(root).existsSync(), isTrue,
          reason: 'fixture: ${fileOf(root).path} must exist before the call, '
              'or "still there / gone" afterwards proves nothing');
    }
  }

  /// Reads a box back from disk. Check the file FIRST: opening a deleted box
  /// would create it again.
  Future<int> rowsOnDisk(String root) async {
    expect(fileOf(root).existsSync(), isTrue,
        reason: '${nameOf(root)} was deleted');
    final box = await Hive.openBox(nameOf(root));
    final count = box.length;
    await box.close();
    return count;
  }

  group('web sign-out wipe', () {
    test('T1 every box is emptied and closed, none is deleted', () async {
      await seedAll();
      HiveUserSession.debugIsWebForTests = true;

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(HiveUserSession.currentOwnerFullId, isNull);
      expect(HiveUserSession.currentOwnerHash, isNull);
      expect(HiveUserSession.currentOwnerListenable.value, isNull);
      for (final root in HiveUserSession.userScopedBoxRoots) {
        expect(Hive.isBoxOpen(nameOf(root)), isFalse, reason: root);
        expect(await rowsOnDisk(root), 0, reason: root);
      }
      expect(reported, isNot(contains(_wipeReason)));
    });

    test('T2 a box that was already closed is emptied too', () async {
      await seedAll();
      const root = HiveService.workoutBoxName;
      await Hive.box(nameOf(root)).close();
      HiveUserSession.debugIsWebForTests = true;

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(Hive.isBoxOpen(nameOf(root)), isFalse);
      expect(await rowsOnDisk(root), 0);
    });

    test('T3a a first attempt that fails is retried on a new box', () async {
      await seedAll();
      HiveUserSession.debugIsWebForTests = true;
      const failing = HiveService.userBoxName;
      final boxesSeen = <Box<dynamic>>[];
      HiveUserSession.debugBeforeWebWipeClear = (root) async {
        if (root != failing) return;
        boxesSeen.add(Hive.box(nameOf(root)));
        if (boxesSeen.length == 1) throw StateError('first attempt');
      };

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(boxesSeen, hasLength(2));
      expect(identical(boxesSeen[0], boxesSeen[1]), isFalse,
          reason: 'the second attempt must reopen the box (new connection)');
      expect(await rowsOnDisk(failing), 0);
      expect(reported, isNot(contains(_wipeReason)));
    });

    test(
        'T3b a box that fails twice is reported once, left closed and not '
        'deleted; the others are emptied', () async {
      await seedAll();
      HiveUserSession.debugIsWebForTests = true;
      const failing = HiveService.userBoxName;
      var attempts = 0;
      HiveUserSession.debugBeforeWebWipeClear = (root) async {
        if (root != failing) return;
        attempts++;
        throw StateError('every attempt');
      };

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(attempts, 2);
      expect(reported.where((r) => r == _wipeReason), hasLength(1));
      expect(HiveUserSession.currentOwnerFullId, isNull);
      for (final root in HiveUserSession.userScopedBoxRoots) {
        expect(Hive.isBoxOpen(nameOf(root)), isFalse, reason: root);
        expect(await rowsOnDisk(root), root == failing ? 1 : 0, reason: root);
      }
    });

    test('T4 not on web the box files are deleted, as before', () async {
      await seedAll();
      HiveUserSession.debugIsWebForTests = false;

      await HiveUserSession.deleteAllFilesForCurrentUser();

      for (final root in HiveUserSession.userScopedBoxRoots) {
        expect(fileOf(root).existsSync(), isFalse, reason: root);
      }
    });

    test('T7 singletons are told the user changed on the web path', () async {
      await seedAll();
      HiveUserSession.debugIsWebForTests = true;
      var calls = 0;
      SingletonLifecycleRegistry.register('oi526_test', () => calls++);
      addTearDown(
          () => SingletonLifecycleRegistry.register('oi526_test', () {}));

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(calls, 1);
    });

    // OI-541: the kill switch is gone. T5, T6 and T9 proved it; these prove
    // that nothing reads it any more.
    test("T5' a legacy stored true under the old key is ignored", () async {
      await seedAll();
      // A LITERAL: the constant that named this key no longer exists.
      await HiveService.instance.migrationBox
          .put('disable_web_wipe_without_delete', true);
      HiveUserSession.debugIsWebForTests = true;

      await HiveUserSession.deleteAllFilesForCurrentUser();

      for (final root in HiveUserSession.userScopedBoxRoots) {
        expect(Hive.isBoxOpen(nameOf(root)), isFalse, reason: root);
        // rowsOnDisk checks the FILE first: a delete would fail it here.
        expect(await rowsOnDisk(root), 0, reason: root);
      }
    });

    test("T9' the web wipe does not depend on migrationBox (and reports nothing)",
        () async {
      await seedAll();
      await Hive.box(HiveService.migrationBoxName).close();
      HiveUserSession.debugIsWebForTests = true;

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(reported, isEmpty,
          reason: 'OI-526 gap 1 reads the hardening switch from migrationBox at '
              'the start of the wipe, SILENTLY: an unreadable box leaves the '
              'fix ON and reports nothing (HiveUserSession._refreshHardeningSwitch)');
      for (final root in HiveUserSession.userScopedBoxRoots) {
        expect(await rowsOnDisk(root), 0, reason: root);
      }
    });

    test('T8 presence: one platform getter decides, defaulting to kIsWeb', () {
      final src = stripDartComments(
          File('lib/core/services/hive_user_session.dart').readAsStringSync());
      expect(
          src,
          contains(
              'static bool get _isWeb => debugIsWebForTests ?? kIsWeb;'));
      expect(src, contains('final wipeInPlace = _isWeb;'));
    });
  });

  group('cross-tab sign-out reload', () {
    final signedIn = Session(
      accessToken: 'token',
      tokenType: 'bearer',
      user: const User(
        id: kTestUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-11-30T00:00:00Z',
      ),
    );

    // Another tab signed out: gotrue broadcasts it with no reason.
    const fromOtherTab =
        AuthState(AuthChangeEvent.signedOut, null, fromBroadcast: true);

    group('T10 shouldReloadForSignOut', () {
      bool decide({
        bool isWeb = true,
        bool heldSession = true,
        bool ownSignOutRunning = false,
        AuthState state = fromOtherTab,
      }) =>
          shouldReloadForSignOut(
            isWeb: isWeb,
            heldSession: heldSession,
            state: state,
            ownSignOutRunning: ownSignOutRunning,
          );

      test('another tab signed out', () => expect(decide(), isTrue));

      test('this tab\'s own session expired', () {
        expect(
            decide(
                state: const AuthState(AuthChangeEvent.signedOut, null,
                    signOutReason: SignOutReason.sessionExpired)),
            isTrue);
      });

      test('each condition alone says no', () {
        expect(decide(isWeb: false), isFalse, reason: 'not web');
        expect(decide(heldSession: false), isFalse, reason: 'never signed in');
        expect(decide(ownSignOutRunning: true), isFalse,
            reason: 'inside this tab\'s own sign-out');
        expect(
            decide(
                state: const AuthState(AuthChangeEvent.tokenRefreshed, null,
                    fromBroadcast: true)),
            isFalse,
            reason: 'not a sign-out');
      });

      test('a sign-out this tab asked for never reloads', () {
        for (final reason in <SignOutReason?>[
          SignOutReason.userInitiated,
          SignOutReason.sessionMissing,
          null,
        ]) {
          expect(
              decide(
                  state: AuthState(AuthChangeEvent.signedOut, null,
                      signOutReason: reason)),
              isFalse,
              reason: '$reason');
        }
      });
    });

    group('T11 attachCrossTabSignOutReload', () {
      /// Runs [body] under fake time with a live auth stream. Errors that
      /// escape the zone are collected and must be none.
      void run(
        void Function(
          FakeAsync async,
          StreamController<AuthState> auth,
          int Function() reloads,
        ) body, {
        bool initiallyHeld = false,
        bool isWeb = true,
        bool Function()? ownSignOutRunning,
        void Function()? onReload,
      }) {
        final escaped = <Object>[];
        fakeAsync((async) {
          runZonedGuarded(() {
            final auth = StreamController<AuthState>.broadcast();
            var reloads = 0;
            attachCrossTabSignOutReload(
              auth.stream,
              initiallyHeld: initiallyHeld,
              isWeb: isWeb,
              ownSignOutRunning: ownSignOutRunning ?? () => false,
              reload: () {
                reloads++;
                onReload?.call();
              },
            );
            body(async, auth, () => reloads);
          }, (e, st) => escaped.add(e));
          async.flushMicrotasks();
        });
        expect(escaped, isEmpty);
      }

      void emit(
          FakeAsync async, StreamController<AuthState> auth, AuthState state) {
        auth.add(state);
        async.flushMicrotasks();
      }

      final sessionEvent = AuthState(AuthChangeEvent.signedIn, signedIn);

      test('one reload, 500 ms after the first matching event', () {
        run((async, auth, reloads) {
          emit(async, auth, sessionEvent);
          emit(async, auth, fromOtherTab);
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(milliseconds: 499));
          expect(reloads(), 0);
          async.elapse(const Duration(milliseconds: 1));
          expect(reloads(), 1);
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 5));
          expect(reloads(), 1);
        });
      });

      test('a page that never held a session does not reload', () {
        run((async, auth, reloads) {
          emit(async, auth,
              const AuthState(AuthChangeEvent.initialSession, null));
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 5));
          expect(reloads(), 0);
        });
      });

      test('a session held before the attach counts (the replay gap)', () {
        run((async, auth, reloads) {
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 1));
          expect(reloads(), 1);
        }, initiallyHeld: true);
      });

      test('off the web the listener never reloads', () {
        run((async, auth, reloads) {
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 5));
          expect(reloads(), 0);
        }, initiallyHeld: true, isWeb: false);
      });

      test('a later event with no session does not forget the held one', () {
        run((async, auth, reloads) {
          emit(async, auth, sessionEvent);
          emit(async, auth,
              const AuthState(AuthChangeEvent.initialSession, null));
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 1));
          expect(reloads(), 1);
        });
      });

      test('the own-sign-out flag is read when the event arrives', () {
        // On at the event, off by the time the timer would fire: no reload.
        var on = false;
        bool read() => on;
        run((async, auth, reloads) {
          on = true;
          emit(async, auth, fromOtherTab);
          on = false;
          async.elapse(const Duration(seconds: 1));
          expect(reloads(), 0, reason: 'on at the event');
        }, initiallyHeld: true, ownSignOutRunning: read);

        // Off at the event, on afterwards: the reload is already decided.
        on = false;
        run((async, auth, reloads) {
          emit(async, auth, fromOtherTab);
          on = true;
          async.elapse(const Duration(seconds: 1));
          expect(reloads(), 1, reason: 'off at the event');
        }, initiallyHeld: true, ownSignOutRunning: read);
      });

      test('a stream error neither escapes nor ends the listener', () {
        run((async, auth, reloads) {
          auth.addError(const AuthException('refresh failed'));
          async.flushMicrotasks();
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 1));
          expect(reloads(), 1);
        }, initiallyHeld: true);
      });

      test('a reload that throws is reported once', () {
        run((async, auth, reloads) {
          emit(async, auth, fromOtherTab);
          async.elapse(const Duration(seconds: 1));
          expect(reported, ['cross_tab_sign_out_reload']);
        },
            initiallyHeld: true,
            onReload: () => throw StateError('no reload'));
      });
    });

    test('T13 the reload is a fresh start, except on a live confirmation link',
        () {
      String? urlFor(String address, {String pathname = '/'}) => reloadUrlFor(
          href: 'https://app.example.test$address', pathname: pathname);

      for (final address in [
        '/',
        '/#/',
        '/#/home',
        '/#/restoring',
        '/#/restoring?next=%2Fconfirm',
        '/#/reset',
        '/#/sign-in',
        '/#/onboarding/goal',
        '/#/admin',
        '/#/splash',
        '/?code=abc#/home',
        '/#access_token=abc&type=recovery',
        // The query of a confirmation link stays on later screens.
        '/?token_hash=abc#/home',
        '/?token_hash=abc#/restoring?next=%2Fconfirm',
        '/#/home?token_hash=abc',
        // Without a token the confirmation screen starts nothing.
        '/#/confirm',
        '/?type=signup#/confirm',
        '/?token_hash=#/confirm',
      ]) {
        expect(urlFor(address), '/', reason: address);
      }
      expect(urlFor('/app/#/train', pathname: '/app/'), '/app/');
      for (final address in [
        '/?token_hash=abc&type=signup#/confirm',
        '/#/confirm?token_hash=abc',
      ]) {
        expect(urlFor(address), isNull, reason: address);
      }
    });

    test('T12 presence: wired once, after Supabase.initialize, never fatal',
        () {
      final src = stripDartComments(
          File('lib/core/services/supabase_service.dart').readAsStringSync());
      final init = src.indexOf('await Supabase.initialize(');
      final call = src.indexOf('_attachCrossTabSignOutReload();', init);
      expect(init, greaterThan(0));
      expect(call, greaterThan(init));

      final start = src.indexOf('void _attachCrossTabSignOutReload() {');
      final end = src.indexOf('SupabaseClient', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final body = src.substring(start, end).replaceAll(RegExp(r'\s+'), ' ');
      for (final wiring in [
        'try { final auth = Supabase.instance.client.auth; '
            'attachCrossTabSignOutReload( auth.onAuthStateChange,',
        'initiallyHeld: auth.currentSession != null,',
        'isWeb: kIsWeb,',
        'ownSignOutRunning: () => AuthNotifier.signOutInProgress,',
        'reload: () => unawaited(DeletedAccountWatch.settled .whenComplete(reloadCurrentPage) .catchError(',
        '} catch (e, st) {',
      ]) {
        expect(body, contains(wiring));
      }

      final seam = File('lib/core/services/cross_tab_sign_out.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(
          seam,
          contains("import 'page_reload_stub.dart' "
              "if (dart.library.js_interop) 'page_reload_web.dart';"));
      expect(seam, contains('void reloadCurrentPage() => reloadPage();'));

      // CI never compiles the web file, so all of it is pinned: a wrong
      // binding name would only show in a browser.
      final web = stripDartComments(
          File('lib/core/services/page_reload_web.dart').readAsStringSync());
      expect(
          web.replaceAll(RegExp(r'\s+'), ' ').trim(),
          "import 'dart:js_interop'; "
          "import 'reload_url.dart'; "
          "@JS('window.location') external _Location get _location; "
          "@JS('window.history') external _History get _history; "
          'extension type _Location(JSObject _) implements JSObject { '
          'external String get href; external String get pathname; '
          'external void reload(); } '
          'extension type _History(JSObject _) implements JSObject { '
          'external void replaceState(JSAny? data, String unused, String url); } '
          // The address is set first, from the pure rule, and the reload runs
          // even if that step throws.
          'void reloadPage() { try { final url = reloadUrlFor('
          'href: _location.href, pathname: _location.pathname); '
          "if (url != null) _history.replaceState(null, '', url); "
          '} finally { _location.reload(); } }');
    });
  });

  // OI-541: presence-only (a source read can be defeated by indirection);
  // T5' and T9' above are the behavioural half.
  group('the kill switch is gone', () {
    test('no code under lib/ names the switch, its key or its telemetry', () {
      const tokens = [
        'disable_web_wipe_without_delete',
        'webWipeKillSwitchKey',
        'isWebWipeKillSwitchOn',
        'hive_user_session_web_wipe_switch_unreadable',
      ];
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final src = stripDartComments(f.readAsStringSync());
        for (final t in tokens) {
          if (src.contains(t)) hits.add('${f.path}: $t');
        }
      }
      expect(hits, isEmpty);
    });

    test('no `disabled` input is left on the cross-tab reload path', () {
      final seam = stripDartComments(
          File('lib/core/services/cross_tab_sign_out.dart').readAsStringSync());
      final svc = stripDartComments(
          File('lib/core/services/supabase_service.dart').readAsStringSync());
      final start = svc.indexOf('void _attachCrossTabSignOutReload() {');
      final end = svc.indexOf('SupabaseClient', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final wiring = svc.substring(start, end);
      final word = RegExp(r'\bdisabled\b');
      expect(word.hasMatch(seam), isFalse,
          reason: 'cross_tab_sign_out.dart still has a `disabled` input');
      expect(word.hasMatch(wiring), isFalse,
          reason: '_attachCrossTabSignOutReload still passes `disabled`');
    });
  });
}
