@Timeout(Duration(minutes: 5))
library;

// OI-763 (diagnose c4a96e): a phone that still holds the sign-in of an account
// deleted elsewhere clears itself; one whose session merely ended keeps what is
// on it. The REAL sign-in library over a stub server, the REAL sign-out over
// real boxes.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/core/services/auth_session_epoch.dart';
import 'package:icanbefitter/core/services/deleted_account_watch.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/auth/models/sign_out_outcome.dart';
import 'package:icanbefitter/features/auth/services/leave_deleted_account.dart';
import 'package:icanbefitter/features/profile/services/account_deletion.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

const _a = kTestUserId;
const _b = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _roots = HiveUserSession.userScopedBoxRoots;
const _json = {'content-type': 'application/json'};

class _Quiet extends AuthNotifier {
  int unbinds = 0;
  @override
  Future<void> unbindSessionIdentity() async => unbinds++;
}

http.Response _refused(String code, [int status = 403]) =>
    http.Response(jsonEncode({'code': status, 'error_code': code, 'msg': code}),
        status,
        headers: _json);

void main() {
  late Directory dir;
  late SupabaseClient client;
  late ProviderContainer container;
  late StreamSubscription<AuthState> watch;
  late List<String> gone;
  late List<String> askedWith;
  late bool ownSignOut;

  // What the stub server says.
  late http.Response Function() renewal;
  late http.Response Function() whoAmI;

  http.Response session([String user = _a, String token = 'token']) => http.Response(
      jsonEncode({
        'access_token': '$token-of-$user',
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'renew-$user',
        'user': {
          'id': user,
          'aud': 'authenticated',
          'email': 'someone@example.com',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
      200,
      headers: _json);

  setUp(() async {
    dir = await setUpHiveForTests(); // opens A
    AuthSessionEpoch.debugResetForTests();
    gone = [];
    askedWith = [];
    ownSignOut = false;
    renewal = () => _refused('refresh_token_not_found', 400);
    whoAmI = () => _refused('user_not_found');
    client = SupabaseClient(
      'https://fake-project.supabase.co',
      'fake-anon-key',
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return request.url.queryParameters['grant_type'] == 'password'
              ? session()
              : renewal();
        }
        if (path.endsWith('/auth/v1/user')) {
          askedWith.add(request.headers['Authorization'] ?? '');
          return whoAmI();
        }
        return http.Response('', 204);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    SupabaseService.clientOverrideForTest = client;
    await client.auth
        .signInWithPassword(email: 'someone@example.com', password: 'pw-123456');
    DeletedAccountWatch.onGone = (uid) async => gone.add(uid);
    watch = DeletedAccountWatch.attach(
      client.auth.onAuthStateChange,
      initial: client.auth.currentSession,
      ownSignOutRunning: () => ownSignOut,
      askWhoIAm: client.auth.getUser,
    );
    container = ProviderContainer(
        overrides: [authNotifierProvider.overrideWith(_Quiet.new)]);
  });

  tearDown(() async {
    await watch.cancel();
    container.dispose();
    DeletedAccountWatch.onGone = null;
    SupabaseService.clientOverrideForTest = null;
    debugAuthUidResolverForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    AuthSessionEpoch.debugResetForTests();
    AuthNotifier.debugResetRunStateForTests();
    await client.dispose();
    await tearDownHiveForTests(dir);
  });

  Future<void> renew() async {
    try {
      await client.auth.refreshSession();
    } on AuthException catch (_) {}
    await pumpEventQueue();
    await DeletedAccountWatch.settled;
  }

  group('whether the account is gone', () {
    test('the service knows no such user: gone, asked with the last token',
        () async {
      await renew();
      expect(client.auth.currentSession, isNull);
      expect(askedWith, ['Bearer token-of-$_a']);
      expect(gone, [_a]);
    });

    for (final (name, answer) in [
      ('the session was ended elsewhere', () => _refused('session_not_found')),
      ('the last token has run out', () => _refused('bad_jwt')),
      ('the user is there', session),
      ('the service is down', () => http.Response('busy', 503)),
    ]) {
      test('$name: the phone keeps its data', () async {
        whoAmI = answer;
        await renew();
        expect(client.auth.currentSession, isNull, reason: 'the session ended');
        expect(askedWith, hasLength(1));
        expect(gone, isEmpty);
      });
    }

    test('asked with the token of the last renewal, not of the sign-in', () async {
      renewal = () => session(_a, 'renewed');
      await renew();
      expect(askedWith, isEmpty);
      renewal = () => _refused('refresh_token_not_found', 400);
      await renew();
      expect(askedWith, ['Bearer renewed-of-$_a']);
      expect(gone, [_a]);
    });

    for (final accountGone in [true, false]) {
      test('refused while this phone deletes the account itself: looked at after it'
          '${accountGone ? ', not when the phone is clear' : ''}', () async {
        DeletedAccountWatch.ownDeletionStarted();
        await renew();
        expect(client.auth.currentSession, isNull);
        expect(askedWith, isEmpty);
        expect(gone, isEmpty);
        DeletedAccountWatch.ownDeletionEnded(accountGone: accountGone);
        await pumpEventQueue();
        await DeletedAccountWatch.settled;
        expect(gone, accountGone ? isEmpty : [_a]);
        expect(askedWith, hasLength(accountGone ? 0 : 1));

        // Once, and not again after the next one.
        DeletedAccountWatch.ownDeletionStarted();
        DeletedAccountWatch.ownDeletionEnded(accountGone: false);
        await pumpEventQueue();
        expect(gone, hasLength(accountGone ? 0 : 1));
      });
    }

    test('a session refused after the own deletion ended is looked at', () async {
      DeletedAccountWatch.ownDeletionStarted();
      DeletedAccountWatch.ownDeletionEnded(accountGone: false);
      await renew();
      expect(gone, [_a]);
    });

    test('a switch that cannot be read is on', () async {
      await HiveService.instance.migrationBox.close();
      expect(DeletedAccountWatch.enabled, isTrue);
      await renew();
      expect(gone, [_a]);
    });

    test('a renewal that finds the service down asks nobody', () async {
      renewal = () => http.Response('busy', 503);
      await renew();
      expect(askedWith, isEmpty);
      expect(gone, isEmpty);
    });

    test('a sign-out of the user asks nobody', () async {
      await client.auth.signOut();
      await pumpEventQueue();
      expect(askedWith, isEmpty);
      expect(gone, isEmpty);
    });

    test('a refusal inside the app\'s own sign-out asks nobody', () async {
      ownSignOut = true;
      await renew();
      expect(askedWith, isEmpty);
      expect(gone, isEmpty);
    });

    test('switched off: nothing', () async {
      // The box a sign-out does not empty.
      await HiveService.instance.migrationBox
          .put(DeletedAccountWatch.disableKey, true);
      await renew();
      expect(askedWith, isEmpty);
      expect(gone, isEmpty);
    });

    test('switched off while the service was asked: nothing', () async {
      whoAmI = () {
        unawaited(HiveService.instance.migrationBox
            .put(DeletedAccountWatch.disableKey, true));
        return _refused('user_not_found');
      };
      await renew();
      expect(askedWith, hasLength(1));
      expect(gone, isEmpty);
    });
  });

  test('settled ends only after the phone is cleared (the web page reloads then)',
      () async {
    final clearing = Completer<void>();
    DeletedAccountWatch.onGone = (_) => clearing.future;
    var settled = false;
    try {
      await client.auth.refreshSession();
    } on AuthException catch (_) {}
    await pumpEventQueue();
    unawaited(DeletedAccountWatch.settled.whenComplete(() => settled = true));
    await pumpEventQueue();
    expect(settled, isFalse);
    clearing.complete();
    await pumpEventQueue();
    expect(settled, isTrue);
  });

  test('settled waits for every refused session, not for the last one only',
      () async {
    final first = Completer<void>();
    var calls = 0;
    DeletedAccountWatch.onGone =
        (_) => ++calls == 1 ? first.future : Future.value();
    Future<void> refuse() async {
      try {
        await client.auth.refreshSession();
      } on AuthException catch (_) {}
      await pumpEventQueue();
    }

    await refuse();
    await client.auth
        .signInWithPassword(email: 'someone@example.com', password: 'pw-123456');
    await refuse();
    expect(calls, 2);
    var settled = false;
    unawaited(DeletedAccountWatch.settled.whenComplete(() => settled = true));
    await pumpEventQueue();
    expect(settled, isFalse);
    first.complete();
    await pumpEventQueue();
    expect(settled, isTrue);
  });

  test('a note that cannot be written stops nothing', () async {
    await HiveService.instance.configBox.close();
    await DeletionAsked.remember(_a);
    await DeletionAsked.forget();
    expect(DeletionAsked.uid, isNull);
  });

  group('the app was closed in the middle of its own deletion', () {
    test('a second try met a dead session and no answer: the phone is cleared after it',
        () async {
      // The first try deleted the account; its answer was lost.
      await DeletionAsked.remember(_a);
      DeletedAccountWatch.ownDeletionStarted();
      final code = await runAccountDeletion(
        askServer: () async {
          await renew(); // refused, as for any deleted account
          throw Exception('No active session');
        },
        askWhoIAm: () async => throw TimeoutException('no network'),
        stillThere: DeletionAsked.forget,
        release: const [],
        clearDevice: () async => fail('nobody said that the account is gone'),
        leave: const [],
        report: (_, _, _) {},
      );
      expect(code, 'session_expired');
      expect(DeletionAsked.uid, _a, reason: 'a 401 says nothing about the account');
      whoAmI = () => _refused('bad_jwt');
      DeletedAccountWatch.ownDeletionEnded(accountGone: false);
      await pumpEventQueue();
      await DeletedAccountWatch.settled;
      expect(gone, [_a]);
    });

    test('the last token has run out, so nobody can look: that is enough',
        () async {
      whoAmI = () => _refused('bad_jwt');
      await DeletionAsked.remember(_a);
      await renew();
      expect(askedWith, hasLength(1), reason: 'the service is always asked');
      expect(gone, [_a]);
    });

    // The deletion had failed, and the session ended for another reason.
    for (final (name, answer, noteStays) in [
      ('the session was ended elsewhere', () => _refused('session_not_found'), false),
      ('the user is there', session, false),
      ('the service is down', () => http.Response('busy', 503), true),
      ('too many questions', () => _refused('over_request_rate_limit', 429), true),
      ('a page that is not the service', () => http.Response('<html>', 200), true),
    ]) {
      test('$name: the account may live, nothing is cleared', () async {
        whoAmI = answer;
        await DeletionAsked.remember(_a);
        await renew();
        expect(askedWith, hasLength(1));
        expect(gone, isEmpty);
        expect(DeletionAsked.uid, noteStays ? _a : isNull);
      });
    }

    test('somebody else asked: the service is asked', () async {
      whoAmI = () => _refused('bad_jwt');
      await DeletionAsked.remember(_b);
      await renew();
      expect(askedWith, hasLength(1));
      expect(gone, isEmpty);
    });

    test('an account that is there says nothing about somebody else who asked', () async {
      whoAmI = session;
      await DeletionAsked.remember(_b);
      await renew();
      expect(DeletionAsked.uid, _b);
    });

    test('a renewed session says nothing about somebody else who asked', () async {
      await DeletionAsked.remember(_b);
      renewal = session;
      await renew();
      expect(DeletionAsked.uid, _b);
    });

    test('a session that was renewed after it: the account is there', () async {
      await DeletionAsked.remember(_a);
      renewal = session;
      await renew();
      expect(DeletionAsked.uid, isNull);

      renewal = () => _refused('refresh_token_not_found', 400);
      whoAmI = () => _refused('session_not_found');
      await renew();
      expect(gone, isEmpty);
    });
  });

  group('clearing the phone', () {
    // Hive writes its file names in small letters.
    File file(String root, String user) => File('${dir.path}/'
        '${HiveUserSession.namespacedBoxName(root, user).toLowerCase()}.hive');

    late List<String> steps;

    void wire({String? Function()? signedInNow}) {
      steps = [];
      DeletedAccountWatch.onGone = (uid) => leaveDeletedAccount(
            uid,
            signedInNow: signedInNow ?? () => client.auth.currentUser?.id,
            signOut: () async {
              final outcome =
                  await container.read(authNotifierProvider.notifier).signOut();
              steps.add('cleared');
              return outcome;
            },
            showSignIn: () => steps.add(
                'sign-in, guard ${AuthNotifier.signOutInProgress ? 'up' : 'down'}'),
            say: (outcome, {required cleared}) =>
                steps.add('${outcome.name}, ${cleared ? 'cleared' : 'data left'}'),
          );
    }

    Future<void> fill(String user) async {
      await HiveUserSession.openForUser(user);
      for (final r in _roots) {
        await Hive.box(HiveUserSession.namespacedBoxName(r, user))
            .put('row', 'data of $user');
      }
    }

    test('everything of that account goes, and the screen goes first', () async {
      await fill(_a);
      await HiveService.instance.configBox.put('something', 1);
      // As on a phone: with nobody signed in the boxes refuse to be emptied.
      GuardedBox.testBypassOwnership = false;
      for (final r in _roots) {
        expect(file(r, _a).existsSync(), isTrue, reason: r);
      }
      wire();
      await renew();
      // The push identity on this phone is let go too.
      expect((container.read(authNotifierProvider.notifier) as _Quiet).unbinds,
          1);
      expect(steps, ['sign-in, guard up', 'cleared', 'completed, cleared']);
      expect(HiveUserSession.currentOwnerFullId, isNull);
      for (final r in _roots) {
        expect(file(r, _a).existsSync(), isFalse, reason: r);
      }
      expect(HiveService.instance.configBox.get('something'), isNull);
    });

    test('a box that cannot be wiped: the phone does not say it is clear',
        () async {
      await fill(_a);
      HiveUserSession.debugIsWebForTests = true;
      HiveUserSession.debugBeforeWebWipeClear = (root) async {
        if (root == _roots.last) throw StateError('no');
      };
      addTearDown(() {
        HiveUserSession.debugIsWebForTests = null;
        HiveUserSession.debugBeforeWebWipeClear = null;
      });
      wire();
      await renew();
      expect(steps.last, 'completed, data left');
      expect(HiveUserSession.wipeFailuresOf(_a), {_roots.last});

      // A wipe of somebody else says nothing about it, the next one of the
      // same user does.
      HiveUserSession.debugBeforeWebWipeClear = null;
      for (final user in [_b, _a]) {
        await fill(user);
        await HiveUserSession.deleteAllFilesForCurrentUser();
        expect(HiveUserSession.wipeFailuresOf(user), isEmpty);
        expect(HiveUserSession.wipeFailuresOf(_a),
            user == _b ? {_roots.last} : isEmpty);
      }
    });

    test('a file that cannot be deleted: the phone does not say it is clear',
        () async {
      await fill(_a);
      final stuck = HiveUserSession.namespacedBoxName(_roots.last, _a);
      HiveUserSession.debugCloseBoxForTests = (name) async {
        if (name == stuck) throw StateError('no');
      };
      addTearDown(() => HiveUserSession.debugCloseBoxForTests = null);
      wire();
      await renew();
      expect(steps.last, 'completed, data left');
      expect(HiveUserSession.wipeFailuresOf(_a), {_roots.last});

      // A wipe that finds nobody open wiped nothing: the file is still there.
      await HiveUserSession.deleteAllFilesForCurrentUser();
      expect(HiveUserSession.wipeFailuresOf(_a), {_roots.last});
    });

    test('a sign-out that left the user open does not say it is clear', () async {
      final heard = <bool>[];
      await leaveDeletedAccount(_a,
          signedInNow: () => null,
          signOut: () async => SignOutOutcome.completed,
          showSignIn: () {},
          say: (outcome, {required cleared}) => heard.add(cleared));
      expect(HiveUserSession.currentOwnerFullId, _a);
      expect(heard, [false]);
    });

    test('somebody signs in while the old boxes are opened: nothing is cleared',
        () async {
      await fill(_a);
      await HiveUserSession.closeAll();
      final signedIn = <String?>[null, _b];
      wire(signedInNow: () => signedIn.removeAt(0));
      await renew();
      expect(signedIn, isEmpty, reason: 'asked before and after the opening');
      expect(steps, isEmpty);
      expect(file(_roots.first, _a).existsSync(), isTrue);
    });

    test('a sign-out that ended another way is said as it was', () async {
      final heard = <String>[];
      await leaveDeletedAccount(_a,
          signedInNow: () => null,
          signOut: () async {
            await HiveUserSession.deleteAllFilesForCurrentUser();
            return SignOutOutcome.recovered;
          },
          showSignIn: () {},
          say: (outcome, {required cleared}) =>
              heard.add('${outcome.name} $cleared'));
      expect(heard, ['recovered false']);
    });

    test('at a start nobody is open yet: that account\'s files go too',
        () async {
      await fill(_a);
      await HiveUserSession.closeAll();
      expect(file(_roots.first, _a).existsSync(), isTrue);
      wire();
      await renew();
      expect(steps, hasLength(3));
      for (final r in _roots) {
        expect(file(r, _a).existsSync(), isFalse, reason: r);
      }
    });

    test('somebody else is on the phone by then: nothing is touched', () async {
      await fill(_a);
      await fill(_b);
      wire();
      await renew();
      expect(steps, isEmpty);
      expect(HiveUserSession.currentOwnerFullId, _b);
      expect(
          Hive.box(HiveUserSession.namespacedBoxName(_roots.first, _b))
              .get('row'),
          'data of $_b');
    });

    test('somebody has just signed in and is not open yet: nothing is touched',
        () async {
      await fill(_a);
      await HiveUserSession.closeAll();
      wire(signedInNow: () => _b);
      await renew();
      expect(steps, isEmpty);
      expect(HiveUserSession.currentOwnerFullId, isNull,
          reason: 'the old boxes are not opened under them');
      expect(file(_roots.first, _a).existsSync(), isTrue);
    });
  });

  testWidgets('the sign-in screen says why', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: key, home: const Scaffold(body: Text('SIGN IN'))));
    Future<void> say(SignOutOutcome outcome, bool cleared) async {
      ScaffoldMessenger.of(key.currentContext!).removeCurrentSnackBar();
      showDeletedAccountNotice(key.currentContext, outcome, cleared: cleared);
      await tester.pump();
    }

    await say(SignOutOutcome.completed, true);
    expect(find.text(SignOutCopy.accountDeleted), findsOneWidget);
    for (final outcome in SignOutOutcome.values) {
      await say(outcome, false);
      expect(find.text(SignOutCopy.accountDeleted), findsNothing);
      expect(find.text(SignOutCopy.accountDeletedDataLeft),
          outcome == SignOutOutcome.superseded ? findsNothing : findsOneWidget,
          reason: outcome.name);
    }
    showDeletedAccountNotice(null, SignOutOutcome.completed, cleared: true);
  });

  testWidgets('a dialog that is open goes with the screen under it',
      (tester) async {
    final key = GlobalKey<NavigatorState>();
    final router = GoRouter(navigatorKey: key, initialLocation: '/home', routes: [
      GoRoute(path: '/home', builder: (_, _) => const Scaffold(body: Text('HOME'))),
      GoRoute(path: '/sign-in', builder: (_, _) => const Scaffold(body: Text('SIGN IN'))),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    unawaited(showDialog<void>(
        context: key.currentContext!, builder: (_) => const Text('A QUESTION')));
    await tester.pumpAndSettle();
    expect(find.text('A QUESTION'), findsOneWidget);
    router.go('/sign-in');
    await tester.pumpAndSettle();
    expect(find.text('SIGN IN'), findsOneWidget);
    expect(find.text('A QUESTION'), findsNothing);
    router.dispose();
  });

  testWidgets('the page does not wait for ever for the clearing',
      (tester) async {
    DeletedAccountWatch.onGone = (_) => Completer<void>().future;
    final states = StreamController<AuthState>();
    final session = Session(
        accessToken: 'token',
        tokenType: 'bearer',
        user: const User(
            id: _a,
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01T00:00:00Z'));
    final sub = DeletedAccountWatch.attach(
      states.stream,
      initial: session,
      ownSignOutRunning: () => false,
      askWhoIAm: (_) async =>
          throw const AuthException('gone', code: 'user_not_found'),
    );
    states.add(const AuthState(AuthChangeEvent.signedOut, null,
        signOutReason: SignOutReason.sessionExpired));
    await tester.pump();
    var settled = false;
    unawaited(DeletedAccountWatch.settled.whenComplete(() => settled = true));
    await tester.pump(const Duration(seconds: 39));
    expect(settled, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(settled, isTrue);
    unawaited(sub.cancel());
    unawaited(states.close());
  });

  // `_doInitialize` needs a device; what it hands in is read.
  test('wired: the watch before the reload, which waits for it (source)', () {
    String flat(String path) => File(path)
        .readAsStringSync()
        .replaceAll(RegExp(r'//.*'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    final service = flat('lib/core/services/supabase_service.dart');
    expect(
        service,
        contains(
            '_attachDeletedAccountWatch(); _attachCrossTabSignOutReload();'));
    expect(
        service,
        contains(
            'DeletedAccountWatch.settled .whenComplete(reloadCurrentPage) '
            '.catchError((Object e, StackTrace st) => unawaited( '
            "ErrorTelemetry.recordNonFatal(e, st, reason: 'cross_tab_sign_out_reload')))"));
    final watch = service.substring(service.indexOf('DeletedAccountWatch.attach('));
    expect(
        watch.substring(0, watch.indexOf(');')),
        contains('auth.onAuthStateChange, initial: auth.currentSession, '
            'ownSignOutRunning: () => AuthNotifier.signOutInProgress, '
            'askWhoIAm: auth.getUser,'));
    final app = flat('lib/app.dart');
    expect(app, contains('DeletedAccountWatch.onGone = (uid) async {'));
    expect(app, contains('DeletedAccountWatch.onGone = null;'));
    expect(
        app,
        contains('leaveDeletedAccount( uid, '
            'signedInNow: () => SupabaseService.instance.currentUser?.id, '
            'signOut: () async { try { final outcome = '
            'await ref.read(authNotifierProvider.notifier).signOut(); '
            'return outcome; }'));
    expect(
        app,
        contains('catch (e, st) { unawaited(ErrorTelemetry.recordNonFatal(e, st, '
            "reason: 'leave_deleted_account_sign_out')); "
            'if (SupabaseService.instance.currentUser == null) { '
            'await releaseDeviceSessionIdentity(); } '
            'return SignOutOutcome.unrecovered; }'));
    expect(app, contains("showSignIn: () => AppRouter.router.go('/sign-in'),"));
    expect(
        app,
        contains('say: (outcome, {required cleared}) => showDeletedAccountNotice( '
            'AppRouter.navigatorKey.currentContext, outcome, cleared: cleared), ); '
            'if (kIsWeb) await Future<void>.delayed(const Duration(seconds: 4)); };'));
  });
}
