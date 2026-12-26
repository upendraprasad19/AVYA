// The first reload of a new account: `restoring_screen.dart` stops it on the way
// to onboarding, and whoever waits for the user's own logs waited until the next
// start of the app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/services/first_restore.dart';

import '../helpers/dart_source_scan.dart';

void main() {
  test('the plan is uploaded first, then one reload', () async {
    final upload = Completer<void>();
    var reloads = 0;
    final done = reloadOnceAfterOnboarding(
      upload.future,
      alreadyBack: () => false,
      reloading: () => false,
      restoreAndHeal: () async => reloads++,
    );
    await pumpEventQueue();
    expect(reloads, 0, reason: 'the plan is not in the cloud yet');
    upload.complete();
    await done;
    expect(reloads, 1);
  });

  test('none when the logs are back or a reload runs', () async {
    for (final (back, running) in [(true, false), (false, true)]) {
      var reloads = 0;
      await reloadOnceAfterOnboarding(
        Future.value(),
        alreadyBack: () => back,
        reloading: () => running,
        restoreAndHeal: () async => reloads++,
      );
      expect(reloads, 0, reason: 'back $back, running $running');
    }
  });

  test('a failure of either half stays inside', () async {
    await reloadOnceAfterOnboarding(
      Future.error(StateError('no network')),
      alreadyBack: () => false,
      reloading: () => false,
      restoreAndHeal: () async => fail('no reload after a failed upload'),
    );
    await reloadOnceAfterOnboarding(
      Future.value(),
      alreadyBack: () => false,
      reloading: () => false,
      restoreAndHeal: () async => throw StateError('no network'),
    );
  });

  test('both ways a new account reaches the cloud end in it', () {
    final src = stripDartComments(File(
            'lib/features/onboarding/providers/onboarding_provider.dart')
        .readAsStringSync());
    final body = src.substring(
        src.indexOf('Future<void> _syncOnboardingAndPostActions('));
    expect('reloadOnceAfterOnboarding('.allMatches(body), hasLength(2));
    // Only when the account's rows are in the cloud: at once, or by the retry.
    expect(body, contains('synced ? reloadOnceAfterOnboarding(planUpload)'));
    final retry = body.indexOf('auth.refreshSession()');
    expect(body.indexOf('reloadOnceAfterOnboarding('), greaterThan(retry));
  });
}
