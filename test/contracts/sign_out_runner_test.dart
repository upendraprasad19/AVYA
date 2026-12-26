@Timeout(Duration(minutes: 2))
library;

// OI-208 piece C2 - the pure decision and the bounded runner behind
// `AuthNotifier.signOut()`'s outcome. No Hive, no Supabase: every live read is
// a callback, and the runner runs under fakeAsync.
//
// Plan: docs/plans/oi208-signout-outcome.md (section 2.3 the table, 2.5 the
// runner). The real notifier is exercised in
// test/contracts/signout_outcome_behavioral_test.dart.
// Run: flutter test test/contracts/sign_out_runner_test.dart

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/models/sign_out_outcome.dart';
import 'package:icanbefitter/features/auth/services/sign_out_runner.dart';

const _a = 'aaaaaaaa-0000-0000-0000-000000000001';
const _b = 'bbbbbbbb-0000-0000-0000-000000000002';

SignOutVerdict _classify({
  bool hardeningOff = false,
  bool ceiling = false,
  bool skipped = false,
  String? departing = _a,
  String? authNow,
  bool supersededNow = false,
  bool phone = true,
}) =>
    classifySignOut(
      hardeningOff: hardeningOff,
      ceilingHitOrThrew: ceiling,
      skippedAny: skipped,
      departingUid: departing,
      authUidNow: authNow,
      supersededNow: supersededNow,
      deviceHoldsIdentity: phone,
    );

/// An independent oracle written as a decision LIST in a different shape from
/// the function under test, so the exhaustive loop below is not a mirror.
SignOutVerdict _oracle({
  required bool off,
  required bool ceiling,
  required bool skipped,
  required String? departing,
  required String? authNow,
  required bool supersededNow,
  required bool phone,
}) {
  if (off) return SignOutVerdict.completed;
  final stillSignedIn = departing != null && authNow != null && authNow == departing;
  if (stillSignedIn) return SignOutVerdict.notSignedOut;
  if (skipped) return SignOutVerdict.superseded;
  if (!ceiling) return SignOutVerdict.completed;
  if (supersededNow) return SignOutVerdict.superseded;
  return phone ? SignOutVerdict.needsRecovery : SignOutVerdict.completed;
}

void main() {
  group('classifySignOut: one named row per rule', () {
    test('1 the kill switch restores the old path whatever else is true', () {
      expect(
          _classify(hardeningOff: true, ceiling: true, authNow: _a, skipped: true),
          SignOutVerdict.completed);
    });

    test('2 the departing user is still authenticated: notSignedOut', () {
      expect(_classify(ceiling: true, authNow: _a), SignOutVerdict.notSignedOut,
          reason: 'a ceiling before auth.signOut() leaves the session');
      expect(_classify(authNow: _a), SignOutVerdict.notSignedOut,
          reason: 'also on a clean finish: a failed sign-out is not a success');
      expect(_classify(skipped: true, authNow: _a), SignOutVerdict.notSignedOut,
          reason: 'the spurious same-user signedIn skips every step and '
              'the user stays signed in: NOT superseded');
    });

    test('2b a caller with no session can never be notSignedOut', () {
      expect(_classify(departing: null, authNow: null), SignOutVerdict.completed);
      expect(_classify(departing: null, authNow: _a), isNot(SignOutVerdict.notSignedOut),
          reason: 'null departing uid: nothing to still be signed in as');
    });

    test('3 a skipped step while another user is signed in: superseded', () {
      expect(_classify(skipped: true, authNow: _b), SignOutVerdict.superseded);
      expect(_classify(skipped: true, authNow: null), SignOutVerdict.superseded);
    });

    test('4 no ceiling and nothing skipped: completed', () {
      expect(_classify(), SignOutVerdict.completed);
    });

    test('5 web: nothing is bound, so a ceiling is completed (or superseded)', () {
      expect(_classify(ceiling: true, phone: false), SignOutVerdict.completed);
      expect(_classify(ceiling: true, phone: false, supersededNow: true),
          SignOutVerdict.superseded);
    });

    test('6 phone ceiling: the recovery, unless a new sign-in began', () {
      expect(_classify(ceiling: true), SignOutVerdict.needsRecovery);
      expect(_classify(ceiling: true, supersededNow: true),
          SignOutVerdict.superseded,
          reason: 'releasing now would unbind the NEW user');
    });
  });

  test('exhaustive: every input combination agrees with the oracle', () {
    var rows = 0;
    for (final off in [false, true]) {
      for (final ceiling in [false, true]) {
        for (final skipped in [false, true]) {
          for (final departing in [null, _a]) {
            for (final authNow in [null, _a, _b]) {
              for (final sup in [false, true]) {
                for (final phone in [false, true]) {
                  rows++;
                  expect(
                    classifySignOut(
                      hardeningOff: off,
                      ceilingHitOrThrew: ceiling,
                      skippedAny: skipped,
                      departingUid: departing,
                      authUidNow: authNow,
                      supersededNow: sup,
                      deviceHoldsIdentity: phone,
                    ),
                    _oracle(
                      off: off,
                      ceiling: ceiling,
                      skipped: skipped,
                      departing: departing,
                      authNow: authNow,
                      supersededNow: sup,
                      phone: phone,
                    ),
                    reason: 'off=$off ceiling=$ceiling skipped=$skipped '
                        'departing=$departing authNow=$authNow sup=$sup phone=$phone',
                  );
                }
              }
            }
          }
        }
      }
    }
    expect(rows, 2 * 2 * 2 * 2 * 3 * 2 * 2);
  });

  group('runSignOutBounded (fakeAsync)', () {
    const ceiling = Duration(seconds: 20);
    const recovery = Duration(seconds: 3);

    /// Runs one sign-out and records everything observable.
    ({
      Future<SignOutOutcome> Function() start,
      List<String> log,
    }) rig({
      required Future<void> Function() teardown,
      Future<void> Function()? release,
      bool off = false,
      Set<String> skipped = const {},
      String? departing = _a,
      String? Function()? authNow,
      bool Function()? supersededNow,
      bool phone = true,
    }) {
      final log = <String>[];
      return (
        log: log,
        start: () => runSignOutBounded(
              teardown: teardown,
              ceiling: ceiling,
              recoveryCeiling: recovery,
              hardeningOff: off,
              skippedSteps: () => skipped,
              departingUid: departing,
              authUidNow: authNow ?? () => null,
              supersededNow: supersededNow ?? () => false,
              deviceHoldsIdentity: phone,
              releaseIdentity: () async {
                log.add('release');
                await (release ?? () async {})();
              },
              onCeiling: () => log.add('onCeiling'),
              report: (e, m) => log.add('$e|$m'),
              onIncomplete: (e, st) =>
                  log.add('incomplete:${e.runtimeType}'),
            ),
      );
    }

    SignOutOutcome? finish(FakeAsync async, Future<SignOutOutcome> f,
        {Duration after = Duration.zero}) {
      SignOutOutcome? out;
      Object? err;
      f.then((v) => out = v, onError: (Object e) => err = e);
      async.elapse(after);
      async.flushMicrotasks();
      expect(err, isNull);
      return out;
    }

    test('a teardown that finishes: completed, nothing reported', () {
      fakeAsync((async) {
        final r = rig(teardown: () async {});
        final out = finish(async, r.start());
        expect(out, SignOutOutcome.completed);
        expect(r.log, isEmpty);
      });
    });

    test('ceiling then the release returns: recovered, onCeiling FIRST', () {
      fakeAsync((async) {
        final r = rig(teardown: () => Completer<void>().future);
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.recovered);
        expect(r.log, [
          'incomplete:TimeoutException',
          'onCeiling',
          'auth_signout_ceiling_hit|reason=ceiling',
          'release',
          'auth_signout_recovered|attempted',
        ], reason: 'the flag and slot are released BEFORE the recovery runs');
      });
    });

    test('ceiling then the release outlasts its bound: unrecovered (bound)', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future,
            release: () => Completer<void>().future);
        final f = r.start();
        expect(finish(async, f, after: ceiling), isNull,
            reason: 'still inside the recovery bound');
        final out = finish(async, f, after: recovery);
        expect(out, SignOutOutcome.unrecovered);
        expect(r.log.last, 'auth_signout_unrecovered|reason=bound');
      });
    });

    test('ceiling then the release throws: unrecovered (throw)', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future,
            release: () async => throw StateError('sdk'));
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.unrecovered);
        expect(r.log.last, 'auth_signout_unrecovered|reason=throw');
      });
    });

    test('a teardown that THROWS takes the ceiling path (reason throw)', () {
      fakeAsync((async) {
        final r = rig(teardown: () async => throw StateError('boom'));
        final out = finish(async, r.start());
        expect(out, SignOutOutcome.recovered);
        expect(r.log.first, 'incomplete:StateError');
        expect(r.log, contains('auth_signout_ceiling_hit|reason=throw'));
      });
    });

    test('a new sign-in began: superseded and NO release', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future,
            supersededNow: () => true);
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.superseded);
        expect(r.log, isNot(contains('release')));
      });
    });

    test('web: a ceiling is completed and nothing is released', () {
      fakeAsync((async) {
        final r = rig(teardown: () => Completer<void>().future, phone: false);
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.completed);
        expect(r.log, isNot(contains('release')));
        expect(r.log, contains('auth_signout_ceiling_hit|reason=ceiling'));
      });
    });

    test('survivor: still signed in at the ceiling is notSignedOut (survivor)',
        () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future, authNow: () => _a);
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.notSignedOut);
        expect(r.log.last, 'auth_signout_not_signed_out|reason=survivor');
        expect(r.log, isNot(contains('release')),
            reason: 'a signed-in user is not released');
      });
    });

    test('spurious same-user signedIn: notSignedOut with the other reason', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () async {},
            skipped: {'clearAllData', 'wipe', 'authSignOut', 'unbind'},
            authNow: () => _a);
        final out = finish(async, r.start());
        expect(out, SignOutOutcome.notSignedOut);
        expect(r.log.last, 'auth_signout_not_signed_out|reason=spurious_signed_in');
      });
    });

    test('a different user signed in and steps were skipped: superseded', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () async {},
            skipped: {'unbind'},
            authNow: () => _b);
        expect(finish(async, r.start()), SignOutOutcome.superseded);
      });
    });

    test('the kill switch: the old path, completed, no new event, no release',
        () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future,
            off: true,
            authNow: () => _a,
            skipped: {'wipe'});
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.completed);
        expect(r.log, ['incomplete:TimeoutException', 'onCeiling'],
            reason: 'only today\'s logging and the flag/slot release');
      });
    });

    test('a throwing live read counts as its fail-open default (total)', () {
      fakeAsync((async) {
        final r = rig(
            teardown: () => Completer<void>().future,
            authNow: () => throw StateError('read'),
            supersededNow: () => throw StateError('read'));
        final out = finish(async, r.start(), after: ceiling);
        expect(out, SignOutOutcome.recovered,
            reason: 'unreadable uid reads as null, unreadable supersession as '
                'not superseded');
      });
    });

    test('a LATE error of the abandoned teardown reaches no zone handler', () {
      fakeAsync((async) {
        final late = Completer<void>();
        final r = rig(teardown: () => late.future);
        final f = r.start();
        finish(async, f, after: ceiling);
        late.completeError(StateError('late'));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
        // fakeAsync rethrows an uncaught zone error from elapse/flush: reaching
        // this line means the timeout's listener observed it.
      });
    });
  });

  test('SignOutOutcome flags: only unrecovered and notSignedOut need a notice',
      () {
    for (final o in SignOutOutcome.values) {
      expect(o.needsNotice,
          o == SignOutOutcome.unrecovered || o == SignOutOutcome.notSignedOut,
          reason: '$o');
      expect(o.shouldLeaveForSignIn, o != SignOutOutcome.notSignedOut,
          reason: '$o');
    }
  });
}
