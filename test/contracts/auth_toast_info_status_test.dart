// Regression test for diagnose (this batch): the signup "check your email
// (and spam folder) for a confirmation link, then sign in" toast — a
// non-error, expected happy-path message — rendered in the same red
// SnackBar (AppColors.bad) as a genuine sign-in failure, because it was
// forced into AuthStatus.error for lack of any other bucket. Founder: "Red
// toast to be coloured different. Wardroom theme."
//
// Fix: a new AuthStatus.info value + a pure authToastToneFor(status)
// mapping (real production code, not a copy) that gives info the plain bar
// (gold until 2027-01-02, docs/plans/ui-reuse.md PR 5) and leaves error red.
//
// Run: flutter test test/contracts/auth_toast_info_status_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/auth/screens/sign_in_screen.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

String _strip(String s) => s
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .split('\n')
    .map((l) {
      final m = RegExp(r'(?<!:)//').firstMatch(l);
      return m == null ? l : l.substring(0, m.start);
    })
    .join('\n');

void main() {
  group('authToastToneFor (behavioral — pure function)', () {
    test('info is a plain message, never red', () {
      expect(authToastToneFor(AuthStatus.info), WardMessageTone.plain);
    });

    test('error and any other status are red', () {
      for (final s in AuthStatus.values) {
        if (s == AuthStatus.info) continue;
        expect(authToastToneFor(s), WardMessageTone.bad, reason: '$s');
      }
    });
  });

  group('AuthNotifier.signUpWithEmail message classification (structural — '
      'source-grep, same justification pattern used throughout this '
      'directory for provider methods that need a live Supabase session to '
      'exercise end-to-end)', () {
    late String providerSrc;

    setUpAll(() {
      providerSrc = _strip(
        File('lib/features/auth/providers/auth_provider.dart')
            .readAsStringSync(),
      );
    });

    test('the confirmation-pending message uses AuthStatus.info, not .error',
        () {
      final i = providerSrc.indexOf(
        "'Check your email (and spam folder) for a confirmation link, then sign in.'",
      );
      expect(i, isNot(-1), reason: 'message text must be unchanged');
      final before = providerSrc.substring((i - 150).clamp(0, i), i);
      expect(before, contains('AuthStatus.info'));
      expect(before, isNot(contains('AuthStatus.error')));
    });

    test(
        'the "account already exists" message is UNCHANGED — still '
        'AuthStatus.error (regression guard: this fix must not silently '
        'soften a real conflict into a gold toast)', () {
      final i = providerSrc.indexOf(
        "'An account with this email already exists. Please sign in.'",
      );
      expect(i, isNot(-1));
      final before = providerSrc.substring((i - 150).clamp(0, i), i);
      expect(before, contains('AuthStatus.error'));
    });
  });

  group('sign_in_screen.dart renders both statuses through the shared style '
      'mapping (structural)', () {
    late String screenSrc;

    setUpAll(() {
      screenSrc = _strip(
        File('lib/features/auth/screens/sign_in_screen.dart')
            .readAsStringSync(),
      );
    });

    test('ref.listen checks for BOTH AuthStatus.error and AuthStatus.info',
        () {
      expect(screenSrc, contains('AuthStatus.error ||'));
      expect(screenSrc, contains('AuthStatus.info'));
    });

    test('the message takes its tone from authToastToneFor, not a fixed one', () {
      final calls = RegExp(r'wardMessage\(\s*next\.errorMessage![^;]*;').allMatches(screenSrc);
      expect(calls, hasLength(1));
      expect(calls.single.group(0), contains('tone: authToastToneFor(next.status)'));
    });
  });
}
