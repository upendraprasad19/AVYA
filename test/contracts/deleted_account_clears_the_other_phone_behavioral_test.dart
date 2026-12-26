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

  http.Response session([String user = _a]) => http.Response(
      jsonEncode({
        'access_token': 'token-of-$user',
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
      await HiveService.instance.configBox
          .put(DeletedAccountWatch.disableKey, true);
      await renew();
      expect(askedWith, isEmpty);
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

  group('the app was closed in the middle of its own deletion', () {
    test('a refused session is enough, with no question asked', () async {
      whoAmI = () => _refused('bad_jwt');
      await DeletionAsked.remember(_a);
      await renew();
      expect(askedWith, isEmpty);
      expect(gone, [_a]);
    });

    test('somebody else asked: the service is asked', () async {
      whoAmI = () => _refused('bad_jwt');
      await DeletionAsked.remember(_b);
      await renew();
      expect(askedWith, hasLength(1));
      expect(gone, isEmpty);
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
            say: (outcome) => steps.add(outcome.name),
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
      for (final r in _roots) {
        expect(file(r, _a).existsSync(), isTrue, reason: r);
      }
      wire();
      await renew();
      // The push identity on this phone is let go too.
      expect((container.read(authNotifierProvider.notifier) as _Quiet).unbinds,
          1);
      expect(steps, ['sign-in, guard up', 'cleared', 'completed']);
      expect(HiveUserSession.currentOwnerFullId, isNull);
      for (final r in _roots) {
        expect(file(r, _a).existsSync(), isFalse, reason: r);
      }
      expect(HiveService.instance.configBox.get('something'), isNull);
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
    Future<void> say(SignOutOutcome outcome) async {
      ScaffoldMessenger.of(key.currentContext!).removeCurrentSnackBar();
      showDeletedAccountNotice(key.currentContext, outcome);
      await tester.pump();
    }

    for (final outcome in SignOutOutcome.values) {
      await say(outcome);
      final gone = outcome == SignOutOutcome.completed ||
          outcome == SignOutOutcome.recovered;
      expect(find.text(SignOutCopy.accountDeleted),
          gone ? findsOneWidget : findsNothing,
          reason: outcome.name);
      expect(find.byType(SnackBar),
          outcome == SignOutOutcome.superseded ? findsNothing : findsOneWidget,
          reason: outcome.name);
    }
    showDeletedAccountNotice(null, SignOutOutcome.completed);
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
            'DeletedAccountWatch.settled.whenComplete(reloadCurrentPage)'));
    final app = flat('lib/app.dart');
    expect(app, contains('DeletedAccountWatch.onGone = (uid) =>'));
    expect(app, contains('DeletedAccountWatch.onGone = null;'));
  });
}
