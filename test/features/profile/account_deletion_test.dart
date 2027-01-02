// The course of an account deletion in the app (OI-753, OI-431):
// `lib/features/profile/services/account_deletion.dart`, run with the server,
// the sign-in service and the device's steps handed in.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/account_deletion.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, FunctionException;

void main() {
  FunctionException answer(int status, [Object? details]) =>
      FunctionException(status: status, details: details);
  const nobody = AuthException('User from sub claim in JWT does not exist',
      statusCode: '403', code: 'user_not_found');

  late List<String> ran;
  late List<(String, Object)> reports;
  setUp(() {
    ran = [];
    reports = [];
  });

  /// [server]: what the function answers or throws. [whoAmI]: the same for the
  /// sign-in service, null when it knows the user. [broken]: the device's
  /// steps that throw.
  Future<String?> run(Object server, {Object? whoAmI, Set<String> broken = const {}}) {
    Future<void> step(String name) async {
      ran.add(name);
      if (broken.contains(name)) throw StateError(name);
    }

    return runAccountDeletion(
      askServer: () async => server is Map<String, dynamic> ? server : throw server,
      askWhoIAm: () async {
        ran.add('who');
        if (whoAmI != null) throw whoAmI;
      },
      stillThere: () async => ran.add('still there'),
      release: [() => step('pushes'), () => step('identity')],
      clearDevice: () => step('clear'),
      leave: [() => step('sign out')],
      report: (e, st, reason) => reports.add((reason, e)),
    );
  }

  test('who asked is remembered until an answer says that the account is there', () {
    // A 401 is also the answer to a second try after a deletion that worked.
    expect([null, 'cleanup', 'generic', 'session_expired'].where(accountStillThere), isEmpty);
    for (final code in ['rate_limited', 'confirmation_token_mismatch', 'refused', 'storage_failed']) {
      expect(accountStillThere(code), isTrue, reason: code);
    }
  });

  test('gone: the device is unbound first, then cleared and signed out; nobody is asked', () async {
    expect(await run({'success': true}), isNull);
    expect(ran, ['pushes', 'identity', 'clear', 'sign out']);
    expect(reports, isEmpty);
  });

  test('a step of the release that never ends holds nothing up: five seconds, then the phone is cleared', () {
    fakeAsync((time) {
      String? code = 'running';
      runAccountDeletion(
        askServer: () async => {'success': true},
        askWhoIAm: () async {},
        stillThere: () async {},
        release: [() => Completer<void>().future, () async => ran.add('identity')],
        clearDevice: () async => ran.add('clear'),
        leave: [() async => ran.add('sign out')],
        report: (e, st, reason) => reports.add((reason, e)),
      ).then((c) => code = c);
      time.elapse(const Duration(milliseconds: 4900));
      expect(ran, isEmpty);
      time.elapse(const Duration(milliseconds: 200));
      expect(ran, ['identity', 'clear', 'sign out']);
      expect(code, isNull);
      expect(reports.single.$1, 'delete_account_cleanup_failed');
    });
  });

  test('refused: nothing on the device is touched, and it is reported', () async {
    final e = answer(500, {'error': 'auth_delete_failed'});
    expect(await run(e), 'refused');
    expect(ran, ['who', 'still there']);
    expect(reports, [('delete_account_failed', e)]);
    // An error named in a body that came with a 200 is one too.
    reports.clear();
    expect(await run({'error': 'something_new'}), 'something_new');
    expect(reports.single.$1, 'delete_account_failed');
    expect(await run({'error': ''}), isNull, reason: 'an empty error is none');
  });

  test('the renewal could not be stopped: nothing is touched, the user chooses, the server told us itself', () async {
    for (final code in billingNotStopped) {
      ran.clear();
      expect(await run(answer(409, {'error': code, 'request_id': 'x'})), code);
      expect(ran, ['who', 'still there']);
      expect(accountStillThere(code), isTrue);
    }
    expect(reports, isEmpty);
  });

  test('what the user can settle alone is not reported', () async {
    for (final e in [answer(401), Exception('No active session'), answer(429), answer(400, {'error': 'confirmation_token_mismatch'})]) {
      expect(deletionSettledByUser, contains(await run(e)), reason: '$e');
    }
    expect(reports, isEmpty);
    expect(ran.toSet(), {'who', 'still there'});
  });

  test('no answer, or a 401, and the sign-in service knows no such user: it went through', () async {
    for (final e in [answer(504), TimeoutException('x'), answer(401), answer(500), answer(500, {'error': 'internal_error'})]) {
      ran.clear();
      expect(await run(e, whoAmI: nobody), isNull, reason: '$e');
      expect(ran, ['who', 'pushes', 'identity', 'clear', 'sign out']);
    }
    expect(reports, isEmpty);
  });

  test('no answer, and the sign-in service says nothing either: nobody knows, nothing is cleared', () async {
    for (final who in [
      TimeoutException('x'),
      const AuthException('Auth session missing!', statusCode: '400'),
      const AuthException('banned', statusCode: '403', code: 'user_banned'),
    ]) {
      ran.clear();
      expect(await run(answer(504), whoAmI: who), 'generic', reason: '$who');
      expect(ran, ['who']);
    }
  });

  test('the note of who asked goes when somebody says that the account is there', () async {
    // No answer of the server, but the sign-in service knows the user.
    expect(await run(TimeoutException('x')), 'generic');
    expect(ran, ['who', 'still there']);
    // A 401 and no word of the sign-in service: nobody knows.
    ran.clear();
    expect(await run(answer(401), whoAmI: TimeoutException('x')), 'session_expired');
    expect(ran, ['who']);
    // The server refused; the sign-in service says nothing.
    ran.clear();
    expect(await run(answer(429), whoAmI: TimeoutException('x')), 'rate_limited');
    expect(ran, ['who', 'still there']);
  });

  testWidgets('the sign-in service that never answers is waited for ten seconds', (tester) async {
    AccountAnswer? answer;
    unawaited(askForAccount(() => Completer<void>().future).then((v) => answer = v));
    await tester.pump(const Duration(seconds: 9));
    expect(answer, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(answer, AccountAnswer.unknown);
  });

  test('gone, but a step on the device fails: the others run, and the user hears only of what is left', () async {
    expect(await run({'success': true}, broken: {'clear'}), 'cleanup');
    expect(ran, ['pushes', 'identity', 'clear', 'sign out']);
    expect(reports.single.$1, 'delete_account_cleanup_failed');
    ran.clear();
    reports.clear();
    expect(await run({'success': true}, broken: {'pushes', 'sign out', 'identity'}), isNull);
    expect(ran, ['pushes', 'identity', 'clear', 'sign out']);
    expect(reports.map((r) => r.$1), List.filled(3, 'delete_account_cleanup_failed'));
  });

  test('each failure has its own case', () {
    expect(deleteAccountErrorCode(answer(401)), 'session_expired');
    expect(deleteAccountErrorCode(Exception('No active session')), 'session_expired');
    // Pinned since OI-162 slice 4: a 429 is a wait, not a failure.
    expect(deleteAccountErrorCode(answer(429, {'error': 'rate_limited'})), 'rate_limited');
    expect(deleteAccountErrorCode(answer(400, {'error': 'confirmation_token_mismatch'})), 'confirmation_token_mismatch');
    expect(deleteAccountErrorCode(answer(500, {'error': 'auth_delete_failed'})), 'refused');
    // Another 500 does not say where the account is: a fault, or the platform's own answer.
    expect(deleteAccountErrorCode(answer(500, {'error': 'internal_error'})), 'generic');
    expect(deleteAccountErrorCode(answer(500)), 'generic');
    // The function was cut off, or nothing answered: the account may be gone or not.
    for (final e in [answer(504), answer(546), answer(503), TimeoutException('x'), Exception('SocketException: offline')]) {
      expect(deleteAccountErrorCode(e), 'generic', reason: '$e');
    }
  });

  test('each case has its own sentence, and says no more than is known', () {
    const codes = ['session_expired', 'confirmation_token_mismatch', 'rate_limited', 'cleanup', 'generic', 'refused'];
    expect({for (final c in codes) deleteAccountErrorText(c)}, hasLength(codes.length));
    for (final c in ['refused', 'generic', 'rate_limited']) {
      expect(deleteAccountErrorText(c), contains('upendra@icanbefitter.com'), reason: c);
    }
    expect(deleteAccountErrorText('refused'), allOf(contains('still here'), contains('may already be gone')));
    expect(deleteAccountErrorText('generic'), isNot(contains('still here')));
    expect(deleteAccountErrorText('cleanup'), contains('is deleted'));
    // A code of the server that this app version does not know: it answered, so the account is there.
    expect(deleteAccountErrorText('something_new'), deleteAccountErrorText('refused'));
  });

  test('out of tries after the renewal could not be stopped: asked again, or the last way out is shut', () {
    const play = 'billing_not_stopped_play';
    String? ask(String? code, {String? told, bool anyway = false}) =>
        billingToAsk(code, told: told, anyway: anyway);
    expect(ask(play), play);
    expect(ask(play, anyway: true), play);
    expect(ask('billing_not_stopped_web', told: play), 'billing_not_stopped_web');
    expect(ask('rate_limited', told: play), play);
    expect(ask('rate_limited'), isNull);
    expect(ask('rate_limited', told: play, anyway: true), isNull);
    expect(ask('generic', told: play), isNull);
    expect(ask(null, told: play), isNull);
  });
}
