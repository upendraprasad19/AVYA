// OI-526 gap 1 - PRESENCE pins (source-grep, comment-stripped) for the call
// sites that read `HiveUserSession.isSessionWipeRunning`. They prove the term
// is PRESENT; the behaviour behind each is pinned by
// session_wipe_owner_first_behavioral_test.dart (wrapUserScopedBox,
// ensureOpenedForCurrentSession, MigratedKey.write) and the ownerOpenForGate
// truth table in auth_redirect_session_open_guard_test.dart. The router's
// call-site expressions have no behavioural seam (the redirect is a private,
// impure function), so these two pins are all that holds them.
//
// Run: flutter test test/contracts/session_wipe_readers_presence_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

String _src(String path) => stripDartComments(File(path).readAsStringSync());

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  test('the router gate asks ownerOpenForGate, not the bare owner', () {
    final src = _squash(_src('lib/core/router/app_router.dart'));
    expect(
        src,
        contains('ownerOpen: ownerOpenForGate( owner: HiveUserSession.'
            'currentOwnerFullId != null, sessionWipeRunning: '
            'HiveUserSession.isSessionWipeRunning, ),'));
  });

  test('the sign-out redirect guard also honours a running session wipe', () {
    final src = _squash(_src('lib/core/router/app_router.dart'));
    expect(
        src,
        contains('signOutInProgress: _signOutGuardEnabled && '
            '(AuthNotifier.signOutInProgress || '
            'HiveUserSession.isSessionWipeRunning),'));
  });

  test('wrapUserScopedBox serves empty during the wipe, before the fallback',
      () {
    final src = _src('lib/core/services/guarded_box.dart');
    final guard = src.indexOf('HiveUserSession.isSessionWipeRunning');
    final fallback = src.indexOf('guarded_box_auto_open_fallback');
    expect(guard, isNot(-1), reason: 'the wipe guard must exist');
    expect(fallback, isNot(-1));
    expect(guard, lessThan(fallback),
        reason: 'the fallback wraps the closing real box if it runs first');
  });
}
