// Scale phase 4a-2 (docs/plans/scale4-startup-sync.md): the waiting of an app start for the one full reload.
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/launch_reload.dart';
import 'package:icanbefitter/core/services/restore_health.dart';

const a = 'user-a';
const b = 'user-b';

void main() {
  /// Runs [body] with a clock that follows the fake time.
  void timed(void Function(FakeAsync async, LaunchReload<RestoreOutcome> reload) body) {
    fakeAsync((async) {
      final t0 = DateTime.utc(2026, 12, 23, 18);
      body(async, LaunchReload<RestoreOutcome>(outcomeOf: (o) => o, clock: () => t0.add(async.elapsed)));
      expect(async.pendingTimers, isEmpty, reason: 'nothing may keep ticking');
    });
  }

  LaunchReloadEnd? waitFor(FakeAsync async, LaunchReload<RestoreOutcome> r, void Function(LaunchReloadEnd) got) {
    r.settled(a).then(got);
    async.flushMicrotasks();
    return null;
  }

  test('nothing expected and nothing known: no waiting at all', () => timed((async, r) {
        LaunchReloadEnd? got;
        expect(r.knows(a), isFalse);
        waitFor(async, r, (e) => got = e);
        expect(got, LaunchReloadEnd.never);
      }));

  test('it begins late and ends: the waiter goes on at the end, not before', () => timed((async, r) {
        LaunchReloadEnd? got;
        r.expect(a);
        expect(r.knows(a), isTrue);
        waitFor(async, r, (e) => got = e);
        async.elapse(const Duration(seconds: 14));
        final run = r.started(a);
        async.elapse(const Duration(minutes: 2));
        expect(got, isNull, reason: 'longer than 15 s is fine once it has begun');
        r.end(run, RestoreOutcome.success);
        async.flushMicrotasks();
        expect(got, LaunchReloadEnd.success);
      }));

  test('it never begins: 15 s from expect, not from the question', () => timed((async, r) {
        LaunchReloadEnd? got;
        r.expect(a);
        async.elapse(const Duration(seconds: 10));
        waitFor(async, r, (e) => got = e);
        async.elapse(const Duration(milliseconds: 4900));
        expect(got, isNull);
        async.elapse(const Duration(milliseconds: 200));
        expect(got, LaunchReloadEnd.never);
      }));

  test('withdrawn: the waiter goes on at once, and a finished reload stays known', () => timed((async, r) {
        LaunchReloadEnd? got;
        r.expect(a);
        waitFor(async, r, (e) => got = e);
        r.withdraw();
        async.flushMicrotasks();
        expect(got, LaunchReloadEnd.never);

        r.end(r.started(a), RestoreOutcome.success);
        r.withdraw();
        waitFor(async, r, (e) => got = e);
        expect(got, LaunchReloadEnd.success);
      }));

  test('expected only after it began, or even ended (a slow start): nothing is forgotten', () => timed((async, r) {
        LaunchReloadEnd? got;
        final run = r.started(a);
        async.elapse(const Duration(seconds: 3));
        r.expect(a);
        waitFor(async, r, (e) => got = e);
        expect(got, isNull);
        r.end(run, RestoreOutcome.success);
        r.expect(a);
        async.flushMicrotasks();
        expect(got, LaunchReloadEnd.success);
      }));

  test('how it ended', () => timed((async, r) {
        final want = {
          RestoreOutcome.success: LaunchReloadEnd.success,
          RestoreOutcome.partial: LaunchReloadEnd.incomplete,
          RestoreOutcome.failed: LaunchReloadEnd.incomplete,
          RestoreOutcome.cancelled: LaunchReloadEnd.cancelled,
        };
        want.forEach((outcome, end) {
          LaunchReloadEnd? got;
          r.end(r.started(a), outcome);
          waitFor(async, r, (e) => got = e);
          expect(got, end, reason: '$outcome');
        });
      }));

  test('it hangs: 5 min from its begin', () => timed((async, r) {
        LaunchReloadEnd? got;
        r.started(a);
        async.elapse(const Duration(minutes: 1));
        waitFor(async, r, (e) => got = e);
        async.elapse(const Duration(minutes: 3, seconds: 59));
        expect(got, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(got, LaunchReloadEnd.tooLong);
      }));

  test('an ended reload is forgotten after 10 min, a running one is not', () => timed((async, r) {
        r.end(r.started(a), RestoreOutcome.success);
        async.elapse(const Duration(minutes: 10));
        expect(r.knows(a), isTrue);
        async.elapse(const Duration(seconds: 1));
        expect(r.knows(a), isFalse);
        r.started(a);
        async.elapse(const Duration(minutes: 11));
        expect(r.knows(a), isTrue);
      }));

  test('the account changes: the waiter wakes at once', () => timed((async, r) {
        LaunchReloadEnd? got;
        r.expect(a);
        r.started(a);
        waitFor(async, r, (e) => got = e);
        r.accountChanged(b);
        async.flushMicrotasks();
        expect(got, LaunchReloadEnd.never);
        expect(r.knows(a), isFalse);
      }));

  test('the boxes of the SAME account open: nothing is lost', () => timed((async, r) {
        r.expect(a);
        r.accountChanged(a);
        expect(r.knows(a), isTrue);
        final run = r.started(a);
        r.accountChanged(a);
        expect(r.running(a), same(run));
        r.end(run, RestoreOutcome.success);
      }));

  test('sharing: only a run of this account that is still going and not hanging', () => timed((async, r) {
        expect(r.running(a), isNull);
        final run = r.started(a);
        expect(r.running(a), same(run));
        expect(r.running(b), isNull);
        async.elapse(RestoreHealth.staleRun - const Duration(seconds: 1));
        expect(r.running(a), same(run));
        async.elapse(const Duration(seconds: 1));
        expect(r.running(a), isNull, reason: 'whoever joined a hung run would hang too');
        final next = r.started(a);
        r.end(run, RestoreOutcome.failed);
        expect(r.running(a), same(next), reason: 'the old run ends only itself');
        r.end(next, RestoreOutcome.success);
        expect(r.running(a), isNull);
      }));

  test('sharing: only a run that writes into the same boxes (OI-744)', () => timed((async, r) {
        final run = r.started(a, session: 4);
        expect(r.running(a, session: 4), same(run));
        expect(r.running(a, session: 5), isNull, reason: 'a sign-out in between emptied the boxes');
        final next = r.started(a, session: 5);
        expect(r.running(a, session: 5), same(next));
        LaunchReloadEnd? end;
        waitFor(async, r, (e) => end = e);
        r.end(run, RestoreOutcome.success);
        async.flushMicrotasks();
        expect(end, isNull, reason: 'whoever waits, waits for the new one');
        r.end(next, RestoreOutcome.success);
        async.flushMicrotasks();
        expect(end, LaunchReloadEnd.success);
      }));

  test('its own clock runs on, whatever the clock of the phone does', () async {
    final src = File('lib/core/services/launch_reload.dart').readAsStringSync();
    expect('DateTime.now'.allMatches(src).length, 1, reason: 'only where the steady clock begins');
    expect(src, contains('_clock = clock ?? _steady;'));
    final r = LaunchReload<RestoreOutcome>(outcomeOf: (o) => o)..expect(a);
    expect(r.knows(a), isTrue);
    r.end(r.started(a), RestoreOutcome.success);
    expect(await r.settled(a), LaunchReloadEnd.success);
  });

  test('the result reaches everybody who shares the run, and ending twice changes nothing', () => timed((async, r) {
        final run = r.started(a);
        final got = <RestoreOutcome>[];
        run.result.then(got.add);
        run.result.then(got.add);
        r.end(run, RestoreOutcome.partial);
        r.end(run, RestoreOutcome.success);
        async.flushMicrotasks();
        expect(got, [RestoreOutcome.partial, RestoreOutcome.partial]);
      }));
}
