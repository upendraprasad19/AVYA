@Timeout(Duration(minutes: 5))
library;

// OI-526 gap 2 (data-safety half) - BEHAVIOURAL, through the REAL
// `AuthNotifier.signOut()` with real Hive and a real `SupabaseClient` over a
// stub HTTP client.
//
// `signOut()` bounds its teardown with `Future.timeout`, which abandons the
// future: a teardown that outlives the 20 s ceiling keeps running its four
// destructive steps (`clearAllData`, the session wipe, `auth.signOut()`,
// `unbindSessionIdentity()`) and by then the user may have signed in again.
// Each step now asks `_stepMayRun` first; a step that is superseded is skipped,
// the others decide for themselves.
//
// Seams: `AuthNotifier.debugTeardownStepHook` (awaited before each step's check)
// and `AuthNotifier.debugTeardownTrace` (`<step>:run|skip`),
// `AuthSessionEpoch.debugAuthUidResolver` / `debugBump`. Observable effects,
// not only the trace: B's rows, A's rows, the stub client's session, a spy on
// `unbindSessionIdentity`.
//
// Plan: docs/plans/oi208-signout-ceiling.md
// Run: flutter test test/contracts/signout_late_teardown_gate_behavioral_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icanbefitter/core/services/auth_session_epoch.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_sweep.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

const _a = kTestUserId;
const _b = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _roots = HiveUserSession.userScopedBoxRoots;

class _SpyNotifier extends AuthNotifier {
  int unbinds = 0;
  @override
  Future<void> unbindSessionIdentity() async {
    unbinds++;
  }
}

const _json = {'content-type': 'application/json'};

void main() {
  late Directory tempDir;
  late ProviderContainer container;
  late SupabaseClient client;
  late List<String> trace;
  late String? authUid;

  String nameOf(String root, String user) =>
      HiveUserSession.namespacedBoxName(root, user);

  setUp(() async {
    tempDir = await setUpHiveForTests(); // opens A
    trace = <String>[];
    authUid = _a;
    // One identity for every reader, so the test drives them all together.
    debugAuthUidResolverForTests = () => authUid;
    HiveUserSession.debugCurrentUidResolverForTests = () => authUid;
    AuthSessionEpoch.debugResetForTests();
    AuthSessionEpoch.debugAuthUidResolver = () => authUid;
    AuthNotifier.debugTeardownTrace = trace;

    // Rows: A's (open) and B's (persisted from an earlier session).
    for (final r in _roots) {
      await Hive.box(nameOf(r, _a)).put('row', 'A data');
    }
    await HiveUserSession.openForUser(_b);
    for (final r in _roots) {
      await Hive.box(nameOf(r, _b)).put('row', 'B data');
    }
    await HiveUserSession.openForUser(_a);

    // A real client holding a session: whether `auth.signOut()` ran is
    // whether the session is gone afterwards.
    client = SupabaseClient(
      'https://fake-project.supabase.co',
      'fake-anon-key',
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
              jsonEncode({
                'access_token': 'fake-access-token',
                'token_type': 'bearer',
                'expires_in': 3600,
                'refresh_token': 'fake-refresh-token',
                'user': {
                  'id': _a,
                  'aud': 'authenticated',
                  'email': 'a@example.com',
                  'app_metadata': <String, dynamic>{},
                  'user_metadata': <String, dynamic>{},
                  'created_at': '2026-01-01T00:00:00Z',
                },
              }),
              200,
              headers: _json);
        }
        if (path.endsWith('/auth/v1/logout')) {
          return http.Response('', 204);
        }
        return http.Response('{}', 404, headers: _json);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth
        .signInWithPassword(email: 'a@example.com', password: 'pw-123456');
    SupabaseService.clientOverrideForTest = client;
    expect(client.auth.currentSession, isNotNull);

    container = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(_SpyNotifier.new),
    ]);
  });

  tearDown(() async {
    AuthNotifier.debugTeardownStepHook = null;
    AuthNotifier.debugTeardownTrace = null;
    HiveUserSession.debugTeardownStepHookForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    HiveUserSession.debugResetHardeningCacheForTests();
    AuthSessionEpoch.debugResetForTests();
    SupabaseService.clientOverrideForTest = null;
    container.dispose();
    await client.dispose();
    await tearDownHiveForTests(tempDir);
  });

  _SpyNotifier notifier() =>
      container.read(authNotifierProvider.notifier) as _SpyNotifier;

  Future<void> signOut() => notifier().signOut().timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw StateError('HUNG: signOut'));

  dynamic row(String root, String user) {
    final n = nameOf(root, user);
    return Hive.isBoxOpen(n) ? Hive.box(n).get('row') : null;
  }

  bool allRows(String user, String want) =>
      _roots.every((r) => row(r, user) == want);

  /// Opens B's session from inside the teardown (no `signedIn` seen).
  Future<void> openB() async {
    authUid = _b;
    await HiveUserSession.openForUser(_b);
  }

  test('3 nothing moved: every step runs (the normal sign-out)', () async {
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:run',
      'unbind:run',
    ]);
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(client.auth.currentSession, isNull, reason: 'auth.signOut ran');
    expect(notifier().unbinds, 1);
  });

  test('2 a hook that moves the counters at a step boundary: that step skips',
      () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'authSignOut') AuthSessionEpoch.debugBump();
    };
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:skip',
      'unbind:skip',
    ]);
    expect(client.auth.currentSession, isNotNull,
        reason: 'a new sign-in owns the session: auth.signOut must not run');
    expect(notifier().unbinds, 0);
  });

  test('1 B opens while the wipe waits for the lock: ONLY the in-lock check '
      'saves B', () async {
    late Future<void> open;
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step != 'wipe') return;
      final entered = Completer<void>();
      final release = Completer<void>();
      var first = true;
      HiveUserSession.debugTeardownStepHookForTests = (root) async {
        if (!first) return;
        first = false;
        entered.complete();
        await release.future.timeout(const Duration(seconds: 5),
            onTimeout: () => throw StateError('HUNG: release'));
      };
      open = HiveUserSession.openForUser(_b); // holds the lock, closing A
      await entered.future.timeout(const Duration(seconds: 5),
          onTimeout: () => throw StateError('HUNG: entered'));
      // The sign-in lands only AFTER the wipe has queued behind the lock (this
      // hook returns, the pre-lock check passes, the wipe is called).
      Timer(const Duration(milliseconds: 50), () {
        authUid = _b;
        AuthSessionEpoch.debugBump();
        release.complete();
      });
    };
    await signOut();
    await open;
    expect(trace.take(2), ['clearAllData:run', 'wipe:run'],
        reason: 'the pre-lock check passed: nothing had moved yet');
    expect(trace.skip(2), ['authSignOut:skip', 'unbind:skip']);
    expect(HiveUserSession.currentOwnerFullId, _b);
    expect(allRows(_b, 'B data'), isTrue,
        reason: "the wipe saw B's session inside the lock and stood down");
    expect(notifier().unbinds, 0);
  });

  test('4 B opened with no signedIn seen: the wipe, auth.signOut and unbind '
      'are skipped', () async {
    final events = <String>[];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op|${message ?? ''}');
    addTearDown(() => ErrorTelemetry.debugOnLogEventForTests = null);
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') await openB();
    };
    await signOut();
    final superseded =
        events.where((e) => e.startsWith('auth_signout_teardown_superseded'));
    expect(superseded.length, 4, reason: 'one LOW event per skipped step');
    for (final e in superseded) {
      expect(e, isNot(contains(_a.substring(0, 8))),
          reason: 'no uid in the message: it posts under the user signed in now');
      expect(e, isNot(contains(_b.substring(0, 8))));
    }
    expect(trace, [
      'clearAllData:skip',
      'wipe:skip',
      'authSignOut:skip',
      'unbind:skip',
    ]);
    expect(HiveUserSession.currentOwnerFullId, _b);
    expect(allRows(_b, 'B data'), isTrue);
    expect(client.auth.currentSession, isNotNull);
    expect(notifier().unbinds, 0);
  });

  test("5 B signed in (epoch moved, auth B), owner still A: A's wipe RUNS, "
      'auth.signOut and unbind are skipped', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'wipe') {
        authUid = _b;
        AuthSessionEpoch.debugBump();
      }
    };
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:skip',
      'unbind:skip',
    ]);
    expect(HiveUserSession.currentOwnerFullId, isNull,
        reason: "the wipe targets A's session, which is still the owner");
    expect(allRows(_a, 'A data'), isFalse);
    expect(client.auth.currentSession, isNotNull);
    expect(notifier().unbinds, 0);
  });

  test('the client already holds B but the epoch listener has not run: '
      'auth.signOut and unbind are skipped', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'authSignOut') authUid = _b; // NO bump: the lag window
    };
    await signOut();
    expect(trace.skip(2), ['authSignOut:skip', 'unbind:skip']);
    expect(client.auth.currentSession, isNotNull);
    expect(notifier().unbinds, 0);
  });

  test('a new sign-in as another user at the auth step: auth.signOut and '
      'unbind are skipped (their own decision, not the wipe one)', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'authSignOut') {
        authUid = _b;
        AuthSessionEpoch.debugBump();
      }
    };
    await signOut();
    expect(trace.skip(2), ['authSignOut:skip', 'unbind:skip']);
    expect(client.auth.currentSession, isNotNull);
    expect(notifier().unbinds, 0);
  });

  test('the departing uid falls back to the owner when no auth uid was '
      'readable at the start', () async {
    authUid = null; // nothing readable at the start, owner A
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') authUid = _a; // readable again, same user
    };
    await signOut();
    expect(trace.first, 'clearAllData:run',
        reason: 'departing = owner A, so A authenticated now is not "another '
            'user"');
    expect(allRows(_a, 'A data'), isFalse);
  });

  test('6 owner null, auth B, B boxes open, generation unmoved: the clear '
      "leaves B's boxes alone", () async {
    // B's open is mid-flight: its boxes are open, the owner is not set yet,
    // and wrapUserScopedBox falls back to a REAL box over them.
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step != 'clearAllData') return;
      await HiveUserSession.closeAll(); // owner null, A's boxes closed
      for (final r in _roots) {
        await Hive.openBox(nameOf(r, _b));
      }
      authUid = _b;
      AuthSessionEpoch.debugBump();
      await HiveService.instance.syncBox.put('row', 'B shared');
    };
    await signOut();
    expect(trace.first, 'clearAllData:skip');
    expect(allRows(_b, 'B data'), isTrue,
        reason: "a late clearAllData must not empty B's already-open boxes");
    expect(HiveService.instance.syncBox.get('row'), 'B shared');
  });

  test('8 A signed in again (same-owner open): every destructive step is '
      'skipped', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') {
        AuthSessionEpoch.debugBump();
        await HiveUserSession.openForUser(_a); // same owner: no-op
      }
    };
    await signOut();
    expect(trace, [
      'clearAllData:skip',
      'wipe:skip',
      'authSignOut:skip',
      'unbind:skip',
    ]);
    expect(allRows(_a, 'A data'), isTrue);
    expect(HiveUserSession.currentOwnerFullId, _a);
    expect(client.auth.currentSession, isNotNull);
  });

  test("15 departing B, owner A at start and now: A's teardown runs "
      'completely', () async {
    authUid = _b; // this tab is signed in as B while its Hive owner is A
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:run',
      'unbind:run',
    ]);
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(notifier().unbinds, 1);
  });

  test('a resolver that throws: every step runs (fail open)', () async {
    var arm = false;
    AuthSessionEpoch.debugAuthUidResolver = () {
      if (arm) throw StateError('boom');
      return authUid;
    };
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') arm = true; // after the start capture
    };
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:run',
      'unbind:run',
    ]);
    expect(notifier().unbinds, 1);
  });

  test('5 the kill switch ENGAGED: every step runs with the counters moved',
      () async {
    await HiveService.instance.migrationBox
        .put(HiveUserSession.hardeningSwitchKey, true);
    await HiveUserSession.openForUser(_a); // refreshes the cache (under lock)
    expect(HiveUserSession.isSignOutHardeningOff, isTrue);
    // A shared-box row: it is wiped by clearAllData only when NO callback is
    // passed (the in-lock check of the wipe is switched off too, so the owner
    // alone cannot tell the two apart).
    await HiveService.instance.syncBox.put('row', 'shared');
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') {
        AuthSessionEpoch.debugBump();
        authUid = _b;
        await HiveUserSession.openForUser(_b);
      }
    };
    await signOut();
    expect(trace, [
      'clearAllData:run',
      'wipe:run',
      'authSignOut:run',
      'unbind:run',
    ]);
    expect(notifier().unbinds, 1);
    // The effects, not only the trace: with the switch ENGAGED no callback is
    // passed, so the late teardown clears and wipes the session that is open
    // now (B's), exactly as before this gate existed.
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(client.auth.currentSession, isNull);
    expect(HiveService.instance.syncBox.get('row'), isNull,
        reason: 'clearAllData ran with no callback');
    await HiveService.instance.migrationBox
        .delete(HiveUserSession.hardeningSwitchKey);
  });

  group('presence pins on _teardown (a VM runs no pushes)', () {
    final src = File('lib/features/auth/providers/auth_provider.dart')
        .readAsStringSync();
    final start = src.indexOf('Future<void> _teardown(TeardownGate gate)');
    final end = src.indexOf('\n  /// OI-51', start);
    final body = src.substring(start, end);

    test('the start capture precedes both pushes', () {
      // OI-208 C2: `_performSignOut` owns the gate and captures it on its
      // first synchronous lines (before any await, so before the two pushes
      // inside `_teardown`); `_teardown` receives it and never captures a
      // second, later one.
      expect(start, greaterThan(0));
      final perform = src.indexOf('Future<SignOutOutcome> _performSignOut(');
      expect(perform, greaterThan(0));
      final capture =
          src.indexOf('final gate = TeardownGate.capture();', perform);
      expect(capture, greaterThan(perform));
      expect(capture, lessThan(start),
          reason: 'the gate is captured in _performSignOut, before _teardown');
      expect(src.indexOf('_teardown(gate)', perform), greaterThan(capture));
      expect(body, isNot(contains('TeardownGate.capture()')),
          reason: '_teardown must use the gate it is given, not capture its own');
      expect(body.indexOf('pushCoachChatClearedAt('), greaterThan(0));
      expect(body.indexOf('pushTargetHistory('), greaterThan(0));
      expect(body.indexOf('pushCoachCardOutcomes('), greaterThan(0));
    });

    test('clearAllData and the wipe are handed their callback', () {
      expect(body, contains('clearAllData(\n'));
      expect(body, contains('stillCurrent: gateOff ? null : gate.clearStillCurrent'));
      expect(body,
          contains('stillCurrent: gateOff ? null : gate.wipeStillCurrent'));
    });

    test('each of the four steps IS the condition of its own if', () {
      // The pre-check is redundant with the in-step callback for the two Hive
      // steps (the callback is asked later, with fresher values), so a VM
      // cannot see it ignored: this presence pin is its protection.
      for (final step in ['clearAllData', 'wipe', 'authSignOut', 'unbind']) {
        expect(body, contains("if (_stepMayRun(gate, '$step')) {"));
      }
      expect(body, contains('unbindSessionIdentity()'));
    });

    test('_stepMayRun is not a Future and sits after the OI-51 method', () {
      final h = src.indexOf('bool _stepMayRun(TeardownGate gate, String step)');
      expect(h, greaterThan(end));
    });
  });

  // Weight photo timeline, slice 1b PR 1
  // (docs/plans/weight-photo-device-wipe.md): the on-device photo files are
  // emptied by the gotrue `signedOut` event, with the binder wired as
  // `SupabaseService._attachProgressPhotoFileSweep` wires it (the client's own
  // stream, the client's own live user).
  group('the on-device photo files follow the auth session', () {
    late Directory photoRoot;
    late ProgressPhotoFileQueue photoQueue;
    StreamSubscription<AuthState>? photoSub;

    setUp(() async {
      photoRoot = Directory('${tempDir.path}/cache/$kProgressPhotoFilesDir');
      await photoRoot.create(recursive: true);
      photoQueue = ProgressPhotoFileQueue();
      photoSub = attachProgressPhotoFileSweep(
        client.auth.onAuthStateChange,
        isReady: () => true,
        liveUid: () => client.auth.currentUser?.id,
        root: () async => photoRoot,
        queue: photoQueue,
        isWeb: false,
      );
      await photoQueue.pending;
      // Events already on the stream (the sign-in of setUp) are replayed to
      // this late listener asynchronously: let them be evaluated first.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await photoQueue.pending;
    });

    tearDown(() async {
      await photoSub?.cancel();
    });

    Future<File> photoOf(String user) async {
      final f = File('${photoRoot.path}/$user/photo.jpg');
      await f.parent.create(recursive: true);
      await f.writeAsString('bytes');
      return f;
    }

    /// The event is delivered asynchronously: awaiting the queue alone could
    /// pass before the sweep was even queued.
    Future<void> untilEmpty() async {
      final until = DateTime.now().add(const Duration(seconds: 2));
      while (photoRoot.listSync().isNotEmpty) {
        if (DateTime.now().isAfter(until)) {
          fail('the photo files were not emptied within 2 s: '
              '${photoRoot.listSync().length} entries left');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('the harness user id is one the rule keeps (else this group proves '
        'nothing)', () {
      expect(photoFileSweepFor(ready: true, liveUid: _a),
          isA<PhotoFileSweepKeep>());
    });

    test('signed in: an auth event keeps the user\'s own file', () async {
      final mine = await photoOf(_a);
      final theirs = await photoOf(_b);
      await client.auth.refreshSession();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await photoQueue.pending;
      expect(mine.existsSync(), isTrue);
      expect(theirs.existsSync(), isFalse);
    });

    test('the real AuthNotifier.signOut(): the files are gone', () async {
      final mine = await photoOf(_a);
      expect(mine.existsSync(), isTrue);
      await signOut();
      expect(trace, [
        'clearAllData:run',
        'wipe:run',
        'authSignOut:run',
        'unbind:run',
      ]);
      await untilEmpty();
      expect(photoRoot.existsSync(), isTrue);
    });

    test('deleting the account (clearAllData, then a global sign-out): the '
        'files are gone', () async {
      final mine = await photoOf(_a);
      expect(mine.existsSync(), isTrue);
      await UserRepository.instance.clearAllData();
      expect(mine.existsSync(), isTrue,
          reason: 'clearing Hive is not what empties the files');
      await client.auth.signOut(scope: SignOutScope.global);
      await untilEmpty();
    });

    test('a superseded sign-out that never reaches auth.signOut keeps the '
        'files of the user who is still signed in', () async {
      final mine = await photoOf(_a);
      AuthNotifier.debugTeardownStepHook = (step) async {
        if (step == 'authSignOut') AuthSessionEpoch.debugBump();
      };
      await signOut();
      expect(trace.skip(2), ['authSignOut:skip', 'unbind:skip']);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await photoQueue.pending;
      expect(client.auth.currentSession, isNotNull);
      expect(mine.existsSync(), isTrue);
    });
  });
}
