// A sign-up that waits for the link in the mail: the form gives way to the
// sign-in step with a line that stays. Before, a bar of four seconds was the
// only word of it, over a form that still said CREATE ACCOUNT.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/auth/screens/sign_in_screen.dart';

const _notice = ValueKey('confirmation_sent_notice');

class _Unconfirmed extends AuthNotifier {
  _Unconfirmed({this.registered = false, this.status = AuthStatus.info});
  bool registered;
  final AuthStatus status;
  int resent = 0;

  @override
  Future<bool?> checkEmailRegistered(String email) async => registered;

  @override
  Future<void> signUpWithEmail(String email, String password,
      {String? termsAcceptedAt,
      String? termsVersion,
      String? referralCode}) async {
    state = state.copyWith(status: status, errorMessage: 'the answer');
  }

  @override
  Future<void> signInWithEmail(String email, String password) async {
    state = state.copyWith(
        status: AuthStatus.error, errorMessage: 'Email not confirmed');
  }

  @override
  Future<void> resendConfirmationEmail(String email) async {
    resent++;
    state = state.copyWith(status: AuthStatus.info, errorMessage: 'resent');
  }
}

Future<void> _open(WidgetTester tester, _Unconfirmed notifier) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [authNotifierProvider.overrideWith(() => notifier)],
    child: const MaterialApp(home: SignInScreen()),
  ));
  await tester.pumpAndSettle();
  final email = find.byType(TextFormField).first;
  await tester.ensureVisible(email);
  await tester.enterText(email, 'fresh@example.com');
  await tester.ensureVisible(find.text('CONTINUE'));
  await tester.tap(find.text('CONTINUE'));
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String button) async {
  final password = find.byType(TextFormField).first;
  await tester.ensureVisible(password);
  await tester.enterText(password, 'secret123');
  await tester.ensureVisible(find.text(button));
  await tester.tap(find.text(button));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the sign-in step takes over and names the address',
      (tester) async {
    final notifier = _Unconfirmed();
    await _open(tester, notifier);
    await _submit(tester, 'CREATE ACCOUNT');

    expect(find.byKey(_notice), findsOneWidget);
    expect(find.textContaining('link to fresh@example.com'), findsOneWidget);
    expect(tester.getSemantics(find.text('Check your email')),
        isSemantics(isLiveRegion: true), reason: 'a screen reader says it');
    expect(find.text('CREATE ACCOUNT'), findsNothing);
    expect(find.text('SIGN IN WITH EMAIL'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing, reason: 'said once, and lasting');

    await tester.pump(const Duration(seconds: 30));
    expect(find.byKey(_notice), findsOneWidget);

    final resend = find.textContaining('Resend it');
    await tester.ensureVisible(resend);
    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(notifier.resent, 1);
    expect(find.text('resent'), findsOneWidget,
        reason: 'on the sign-in step an info answer is still a bar');
    expect(find.byKey(_notice), findsOneWidget);
  });

  testWidgets('a sign-up that failed keeps the form', (tester) async {
    await _open(tester, _Unconfirmed(status: AuthStatus.error));
    await _submit(tester, 'CREATE ACCOUNT');
    expect(find.byKey(_notice), findsNothing);
    expect(find.text('CREATE ACCOUNT'), findsOneWidget);
    expect(find.text('the answer'), findsOneWidget);
  });

  testWidgets('a known address that signs in sees no such line',
      (tester) async {
    await _open(tester, _Unconfirmed(registered: true));
    await _submit(tester, 'SIGN IN WITH EMAIL');
    expect(find.byKey(_notice), findsNothing);
  });

  testWidgets('another address starts clean', (tester) async {
    final notifier = _Unconfirmed();
    await _open(tester, notifier);
    await _submit(tester, 'CREATE ACCOUNT');
    final change = find.textContaining(RegExp('change|different', caseSensitive: false));
    await tester.ensureVisible(change.first);
    await tester.tap(change.first);
    await tester.pumpAndSettle();
    expect(find.byKey(_notice), findsNothing);
    expect(find.text('CONTINUE'), findsOneWidget);

    // The next one has an account: its sign-in step names no mail.
    notifier.registered = true;
    await tester.enterText(find.byType(TextFormField).first, 'old@example.com');
    await tester.ensureVisible(find.text('CONTINUE'));
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('SIGN IN WITH EMAIL'), findsOneWidget);
    expect(find.byKey(_notice), findsNothing);
  });
}
