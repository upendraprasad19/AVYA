@Timeout(Duration(minutes: 3))
library;

// Weight photo timeline, slice 1b PR 1 (docs/plans/weight-photo-device-wipe.md):
// the binder that turns auth events into sweeps, on a real temp directory, plus
// one case on a real `SupabaseClient` (a saved session restored while offline)
// and the source pins of where the binder is attached.
//
// Every event test awaits `queue.pending` after the attach (the attach's own
// evaluation would otherwise absorb the event) and creates its directories
// after that point.
//
// Run: flutter test test/contracts/progress_photo_file_sweep_binder_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/progress_photo_files/progress_photo_file_sweep.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _u = '5f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _v = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _w = '7b0a13b2-aaaa-bbbb-cccc-dddddddddddd';

Session _sessionOf(String uid) => Session(
      accessToken: 'token-$uid',
      tokenType: 'bearer',
      user: User(
        id: uid,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );

String _jwt(Map<String, dynamic> payload) {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part(payload)}.sig';
}

void main() {
  late Directory temp;
  late Directory root;
  late StreamController<AuthState> events;
  late ProgressPhotoFileQueue queue;
  late bool ready;
  late String? uid;
  late List<({String reason, Map<String, String>? extra})> reports;
  StreamSubscription<AuthState>? sub;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_binder_');
    root = Directory('${temp.path}/$kProgressPhotoFilesDir');
    await root.create();
    events = StreamController<AuthState>.broadcast();
    queue = ProgressPhotoFileQueue();
    ready = true;
    uid = _u;
    reports = [];
    sub = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) =>
            reports.add((reason: reason, extra: extra));
  });

  tearDown(() async {
    await sub?.cancel();
    await events.close();
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<void> dir(String name) async {
    final f = File('${root.path}/$name/photo.jpg');
    await f.parent.create(recursive: true);
    await f.writeAsString('x');
  }

  List<String> names() => root
      .listSync(followLinks: false)
      .map((e) => e.path.split(Platform.pathSeparator).last)
      .toList()
    ..sort();

  StreamSubscription<AuthState>? attach({
    Future<Directory> Function()? rootOf,
    String? Function()? liveUid,
    Future<PhotoFileSweepResult> Function(Directory, PhotoFileSweep)? sweep,
    bool isWeb = false,
  }) {
    return sub = attachProgressPhotoFileSweep(
      events.stream,
      isReady: () => ready,
      liveUid: liveUid ?? () => uid,
      root: rootOf ?? () async => root,
      queue: queue,
      sweep: sweep ?? sweepProgressPhotoFiles,
      isWeb: isWeb,
    );
  }

  /// Emits and lets the listener run and its evaluation finish.
  Future<void> emit(AuthChangeEvent event, [Session? session]) async {
    events.add(AuthState(event, session));
    await Future<void>.delayed(Duration.zero);
    await queue.pending;
  }

  group('at attach, with no event', () {
    test('a signed-in U: the others go, U stays', () async {
      await dir(_u);
      await dir(_v);
      attach();
      await queue.pending;
      expect(names(), [_u]);
    });

    test('nobody signed in: everything goes', () async {
      uid = null;
      await dir(_u);
      await dir(_v);
      attach();
      await queue.pending;
      expect(names(), isEmpty);
    });

    test('not ready: nothing; an event after it turned ready is evaluated',
        () async {
      ready = false;
      uid = null;
      await dir(_u);
      attach();
      await queue.pending;
      expect(names(), [_u], reason: 'who is signed in is not known yet');
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(names(), [_u], reason: 'still not ready');
      ready = true;
      await emit(AuthChangeEvent.initialSession);
      expect(names(), isEmpty);
    });
  });

  group('on an auth event', () {
    test('signedOut with nobody live: all', () async {
      attach();
      await queue.pending;
      await dir(_u);
      await dir(_v);
      uid = null;
      await emit(AuthChangeEvent.signedOut);
      expect(names(), isEmpty);
    });

    test('signedIn as V: U goes, V stays', () async {
      attach();
      await queue.pending;
      await dir(_u);
      await dir(_v);
      uid = _v;
      await emit(AuthChangeEvent.signedIn, _sessionOf(_v));
      expect(names(), [_v]);
    });

    test('tokenRefreshed for U: U keeps the files', () async {
      attach();
      await queue.pending;
      await dir(_u);
      await emit(AuthChangeEvent.tokenRefreshed, _sessionOf(_u));
      expect(names(), [_u]);
    });

    test('the event\'s own session never decides (events are replayed and '
        'can be stale): the LIVE user does', () async {
      attach();
      await queue.pending;
      await dir(_u);
      // Replayed history of someone else's session, U live throughout.
      await emit(AuthChangeEvent.signedOut, null);
      expect(names(), [_u], reason: 'a stale signedOut must not empty U');
      await emit(AuthChangeEvent.signedIn, _sessionOf(_v));
      expect(names(), [_u], reason: 'a stale signedIn(V) must not remove U');
      await dir(_v);
      await emit(AuthChangeEvent.userUpdated, _sessionOf(_w));
      expect(names(), [_u], reason: 'V is not live: it goes, U stays');
    });

    test('a stream error (an offline token refresh) evaluates nothing; later '
        'events still work', () async {
      attach();
      await queue.pending;
      await dir(_u);
      await dir(_v);
      events.addError(StateError('offline'), StackTrace.current);
      await Future<void>.delayed(Duration.zero);
      await queue.pending;
      expect(names(), [_u, _v]..sort(), reason: 'an error is not an event');
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(names(), [_u]);
    });
  });

  group('the queue', () {
    test('the live user is read when the evaluation RUNS, not when the event '
        'arrived', () async {
      attach();
      await queue.pending;
      await dir(_u);
      await dir(_v);
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      uid = _u;
      events.add(AuthState(AuthChangeEvent.signedIn, _sessionOf(_u)));
      await Future<void>.delayed(Duration.zero);
      uid = _v; // the user changed while the evaluation waited
      gate.complete();
      await queue.pending;
      expect(names(), [_v], reason: 'V is live when it runs: V stays, U goes');
    });

    test('the sweep runs ON the queue: behind a held task it has touched '
        'nothing', () async {
      attach();
      await queue.pending;
      await dir(_v);
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      events.add(const AuthState(AuthChangeEvent.tokenRefreshed, null));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(names(), [_v], reason: 'the held task is still first');
      gate.complete();
      await queue.pending;
      expect(names(), isEmpty);
    });

    test('events that arrive while an evaluation is queued add nothing: one '
        'sweep', () async {
      var sweeps = 0;
      attach(sweep: (d, decision) {
        sweeps++;
        return sweepProgressPhotoFiles(d, decision);
      });
      await queue.pending;
      expect(sweeps, 1, reason: 'the attach evaluation');
      final gate = Completer<void>();
      unawaited(queue.run(() => gate.future));
      for (var i = 0; i < 3; i++) {
        events.add(const AuthState(AuthChangeEvent.tokenRefreshed, null));
      }
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await queue.pending;
      expect(sweeps, 2);
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(sweeps, 3, reason: 'the next event is evaluated again');
    });

    test('an event that arrives while a sweep is RUNNING queues a second '
        'evaluation, which sees the new user', () async {
      final seen = <String>[];
      final entered = Completer<void>();
      final release = Completer<void>();
      var first = true;
      attach(sweep: (d, decision) async {
        seen.add(decision is PhotoFileSweepKeep ? decision.owner : 'all');
        if (first) {
          first = false;
          entered.complete();
          await release.future;
        }
        return sweepProgressPhotoFiles(d, decision);
      });
      await entered.future; // the attach evaluation (U) is inside its sweep
      await dir(_u);
      uid = null;
      events.add(const AuthState(AuthChangeEvent.signedOut, null));
      await Future<void>.delayed(Duration.zero);
      release.complete();
      await queue.pending;
      expect(seen, [_u, 'all']);
      expect(names(), isEmpty,
          reason: 'the sign-out that arrived mid-sweep is not lost');
    });
  });

  group('inputs that fail', () {
    test('liveUid throws an Error: nothing is removed, nothing escapes, the '
        'next event works', () async {
      var broken = true;
      attach(liveUid: () => broken ? throw StateError('late init') : uid);
      await queue.pending;
      await dir(_u);
      await dir(_v);
      await emit(AuthChangeEvent.signedOut);
      expect(names(), [_u, _v]..sort(), reason: 'unknown user: no sweep');
      broken = false;
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(names(), [_u]);
    });

    test('the root cannot be resolved: reported without the error text; a '
        'missing plugin is not reported; later events work', () async {
      Object? failure = const FileSystemException('no cache dir', '/secret/x');
      attach(
          rootOf: () async => failure == null ? root : throw failure);
      await queue.pending;
      expect(reports, hasLength(1));
      expect(reports.single.reason, 'progress_photo_file_sweep_root');
      expect(reports.single.extra, {'thrown_type': 'FileSystemException'});
      failure = MissingPluginException('no path_provider');
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(reports, hasLength(1), reason: 'a unit test without the plugin');
      await dir(_v);
      failure = null;
      await emit(AuthChangeEvent.tokenRefreshed);
      expect(names(), isEmpty);
    });

    test('web: nothing is attached and nothing is evaluated', () async {
      uid = null;
      await dir(_u);
      final s = attach(isWeb: true);
      await queue.pending;
      expect(s, isNull);
      expect(events.hasListener, isFalse);
      expect(names(), [_u]);
    });
  });

  group('a real client', () {
    test('a saved session that is expired, restored while offline, still '
        'names the user: U stays, V goes', () async {
      final client = SupabaseClient(
        'https://fake-project.supabase.co',
        'fake-anon-key',
        httpClient: MockClient((request) async {
          throw const SocketException('offline');
        }),
      );
      addTearDown(client.dispose);
      final expired = DateTime.now()
              .subtract(const Duration(hours: 5))
              .millisecondsSinceEpoch ~/
          1000;
      final saved = jsonEncode({
        'access_token': _jwt({'sub': _u, 'exp': expired}),
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': expired,
        'refresh_token': 'fake-refresh-token',
        'user': {
          'id': _u,
          'aud': 'authenticated',
          'email': 'u@example.com',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      });
      // What `Supabase.initialize` does with a persisted session.
      await client.auth.setInitialSession(saved);
      expect(client.auth.currentSession!.isExpired, isTrue);

      await dir(_u);
      await dir(_v);
      sub = attachProgressPhotoFileSweep(
        client.auth.onAuthStateChange,
        isReady: () => true,
        liveUid: () => client.auth.currentUser?.id,
        root: () async => root,
        queue: queue,
        isWeb: false,
      );
      await queue.pending;
      expect(names(), [_u]);

      // The lazy recovery then fails offline: an error on the stream.
      await dir(_v);
      Object? thrown;
      try {
        await client.auth
            .recoverSession(saved)
            .timeout(const Duration(seconds: 20));
      } catch (e) {
        thrown = e;
      }
      expect(thrown, isNotNull, reason: 'the refresh could not reach the server');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await queue.pending;
      expect(client.auth.currentUser?.id, _u,
          reason: 'offline is not a sign-out');
      expect(names(), contains(_u), reason: "U's files survive an offline start");
    });
  });

  group('where it is attached (source pins, presence only)', () {
    final service =
        File('lib/core/services/supabase_service.dart').readAsStringSync();

    String bodyOf(String signature) {
      final start = service.indexOf(signature);
      expect(start, greaterThanOrEqualTo(0), reason: 'missing $signature');
      final end = service.indexOf('\n  }\n', start);
      expect(end, greaterThan(start));
      return service.substring(start, end);
    }

    test('_doInitialize attaches it after the session was restored', () {
      final body = bodyOf('Future<void> _doInitialize() async {');
      final init = body.indexOf('await Supabase.initialize(');
      final flag = body.indexOf('_initialized = true;');
      final call = body.indexOf('_attachProgressPhotoFileSweep();');
      expect(init, greaterThanOrEqualTo(0));
      expect(flag, greaterThan(init));
      expect(call, greaterThan(flag),
          reason: 'attached earlier, a cold start reads a signed-in user as '
              'nobody and empties their files');
    });

    test('the attach has its own try / catch and reads the LIVE user', () {
      final body = bodyOf('void _attachProgressPhotoFileSweep() {');
      expect(body, contains('try {'));
      expect(body, contains('} catch (e, st) {'));
      expect(body, contains("reason: 'progress_photo_sweep_attach'"));
      expect(body, contains('auth.onAuthStateChange'));
      expect(body, contains('auth.currentUser?.id'));
      // The ONE root function, shared with the cache (slice 1b PR 2).
      expect(body, contains('root: progressPhotoFilesRoot,'));
    });

    test('nothing else attaches it or starts Supabase for it', () {
      final offenders = <String>[];
      for (final e in Directory('lib').listSync(recursive: true)) {
        if (e is! File || !e.path.endsWith('.dart')) continue;
        final path = e.path.replaceAll(r'\', '/');
        if (path == 'lib/core/services/supabase_service.dart' ||
            path.startsWith('lib/core/services/progress_photo_files/')) {
          continue;
        }
        final text = e.readAsStringSync();
        if (text.contains('attachProgressPhotoFileSweep') ||
            text.contains('ProgressPhotoFileSweepBinder') ||
            text.contains('progress_photo_file_sweep.dart')) {
          offenders.add(path);
        }
      }
      expect(offenders, isEmpty);
    });

    test('deleting the account still ends in a gotrue sign-out', () {
      final screen = File(
              'lib/features/profile/screens/delete_account_screen.dart')
          .readAsStringSync();
      final clear = screen.indexOf('UserRepository.instance.clearAllData();');
      final signOut = screen.indexOf('.signOut(scope: SignOutScope.global);');
      expect(clear, greaterThanOrEqualTo(0));
      expect(signOut, greaterThan(clear),
          reason: 'the signedOut event is what empties the photo files');
    });
  });
}
