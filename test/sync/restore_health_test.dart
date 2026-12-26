// Plan docs/plans/restore-honest-result.md 2.3, 2.4: when a reload may report, and when it may be tried again.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/restore_health.dart';

import 'sync_domain_skip_harness.dart';

const _a = 'user-a';
const _ops = {'restore_workout_logs'};

class _Rig {
  _Rig(this.async) {
    health = RestoreHealth(
        clock: () => start.add(async.elapsed).add(skew),
        random: () {
          rolls++;
          return roll;
        },
        readLastOk: () => stamp,
        saveLastOk: (at) => stamp = at)
      ..bind(
        probe: () {
          probes++;
          return probe();
        },
        restoreAndHeal: () {
          restores++;
          return restore();
        },
        busy: () => busy ?? (throw StateError('closed box')),
      )
      ..ownerChanged(_a, liveUid: null);
  }
  final FakeAsync async;
  final start = DateTime.utc(2026, 12, 23, 1);
  Duration skew = Duration.zero;
  double roll = 0.5; // the gap exactly as listed
  late final RestoreHealth health;
  DateTime? stamp;
  int probes = 0;
  int rolls = 0;
  int restores = 0;
  bool? busy = false;
  Future<bool> Function() probe = () async => true;
  Future<void> Function() restore = () async {};

  RestoreStatus get status => health.status.value;

  void run(RestoreOutcome? outcome, {Set<String> ops = _ops, String? uid = _a, String? live = _a, String? owner = _a}) {
    final t = health.begin(uid);
    health.end(t, liveUid: live, ownerUid: owner, outcome: outcome, failedOps: ops);
  }

  /// A retry whose reload ends with [outcome].
  void ending(RestoreOutcome outcome) => restore = () async => run(outcome);

  void resume() {
    unawaited(health.onResumed());
    async.flushMicrotasks();
  }

  void tap() {
    unawaited(health.retryNow());
    async.flushMicrotasks();
  }

  void wait(Duration d) => async.elapse(d);
}

void main() {
  final h = SyncHarness();
  final events = <String>[];
  setUp(() async {
    await h.setUp();
    events.clear();
    ErrorTelemetry.debugOnLogEventForTests = (op, {String? message}) => events.add('$op $message');
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    await h.tearDown();
  });

  void rig(String name, void Function(_Rig r) body) =>
      test(name, () => fakeAsync((async) => body(_Rig(async))));

  group('a first reload', () {
    void first(_Rig r) {
      unawaited(r.health.firstReload());
      r.async.flushMicrotasks();
    }

    rig('runs at once, also right after the one that was stopped, and only once', (r) {
      r
        ..run(RestoreOutcome.cancelled, ops: {})
        ..ending(RestoreOutcome.success);
      first(r);
      expect((r.probes, r.restores), (1, 1));
      expect(events.last, 'restore_retry trigger=first result=restored');
      r
        ..wait(const Duration(hours: 7))
        ..resume();
      expect(r.restores, 1);
    });
    rig('stays owed while the reload beside it is stopped, or breaks off', (r) {
      for (final outcome in [RestoreOutcome.cancelled, null]) {
        final running = r.health.begin(_a);
        first(r);
        expect(r.restores, 0, reason: '$outcome');
        r.health.end(running, liveUid: _a, ownerUid: _a, outcome: outcome);
      }
      r
        ..ending(RestoreOutcome.success)
        ..wait(const Duration(minutes: 20))
        ..resume();
      expect(r.restores, 1);
    });
    rig('waits for an open workout, and comes when the app comes back', (r) {
      r.busy = true;
      first(r);
      expect((r.probes, r.restores), (0, 0));
      r
        ..busy = false
        ..ending(RestoreOutcome.success)
        ..resume();
      expect(r.restores, 1);
    });
    rig('not beside a reload that runs; that one is enough when it ends well', (r) {
      final running = r.health.begin(_a);
      first(r);
      expect(r.probes, 0);
      r.health.end(running, liveUid: _a, ownerUid: _a, outcome: RestoreOutcome.success);
      r
        ..wait(const Duration(hours: 7))
        ..resume();
      expect(r.restores, 0);
    });
    rig('no server: it is tried again, no sooner than a retry', (r) {
      r.probe = () async => false;
      first(r);
      r.probe = () async => true;
      r.resume();
      expect(r.restores, 0);
      r
        ..wait(const Duration(minutes: 10))
        ..resume();
      expect(r.restores, 1);
    });
    rig('one that lost a part is an issue like any other', (r) {
      r.ending(RestoreOutcome.partial);
      first(r);
      expect(r.status.issue!.failedOps, _ops);
    });
    rig('is not owed by the next account', (r) {
      r.busy = true;
      first(r);
      r
        ..busy = false
        ..health.ownerChanged('user-b', liveUid: 'user-b')
        ..resume();
      expect(r.restores, 0);
    });
    rig('a tap on nothing starts none', (r) {
      r.busy = true;
      first(r);
      r
        ..busy = false
        ..tap();
      expect(r.restores, 0);
    });
    for (final key in ['disable_restore_honest_result', 'disable_restore_auto_retry']) {
      test('off with $key', () async {
        await HiveService.instance.configBox.put(key, true);
        fakeAsync((async) {
          final r = _Rig(async);
          first(r);
          expect(r.probes, 0);
        });
      });
    }
  });

  group('what a run may say', () {
    rig('partial sets the issue, success clears it and keeps the time', (r) {
      r.run(RestoreOutcome.partial);
      expect(r.status.issue!.failedOps, _ops);
      expect(r.status.issue!.whole, isFalse);
      expect(r.stamp, isNull);
      r.run(RestoreOutcome.success, ops: {});
      expect(r.status.issue, isNull);
      expect(r.stamp, DateTime.utc(2026, 12, 23, 1));
      r.run(RestoreOutcome.failed, ops: {});
      expect(r.status.issue!.whole, isTrue);
      expect(r.status.lastOkAt, DateTime.utc(2026, 12, 23, 1));
    });
    rig('four failed steps read as the whole', (r) {
      r.run(RestoreOutcome.partial, ops: {'a', 'b', 'c'});
      expect(r.status.issue!.whole, isFalse);
      r.run(RestoreOutcome.partial, ops: {'a', 'b', 'c', 'd'});
      expect(r.status.issue!.whole, isTrue);
    });
    rig('cancelled and thrown change nothing, and no longer count as running', (r) {
      r.run(RestoreOutcome.partial);
      final before = r.status.issue;
      r.run(RestoreOutcome.cancelled, ops: {});
      r.run(null, ops: {});
      expect(r.status.issue, same(before));
      expect(r.health.isRestoring, isFalse);
    });
    rig('nobody signed in, another live user, another open session: silent', (r) {
      r.run(RestoreOutcome.failed, uid: null, live: null, owner: null);
      r.run(RestoreOutcome.failed, live: 'user-b');
      r.run(RestoreOutcome.success, ops: {}, owner: 'user-b');
      expect(r.status.issue, isNull);
      expect(r.stamp, isNull);
    });
    rig('the reload at launch reports although the boxes open during it', (r) {
      r.health.ownerChanged(null, liveUid: null);
      final t = r.health.begin(_a);
      r.health.ownerChanged(_a, liveUid: null);
      r.health.end(t, liveUid: _a, ownerUid: _a, outcome: RestoreOutcome.partial, failedOps: _ops);
      expect(r.status.issue, isNotNull);
    });
    rig('A, B, A: the first run of A stays silent', (r) {
      final t = r.health.begin(_a);
      r.health.ownerChanged('user-b', liveUid: null);
      r.health.ownerChanged(_a, liveUid: null);
      r.health.end(t, liveUid: _a, ownerUid: _a, outcome: RestoreOutcome.success);
      expect(r.stamp, isNull);
      expect(r.health.isRestoring, isFalse);
    });
    test('the time is kept in the account\'s own box, in UTC', () async {
      final health = RestoreHealth(clock: () => DateTime.utc(2026, 12, 23, 1))..ownerChanged(_a, liveUid: null);
      void run(RestoreOutcome o) =>
          health.end(health.begin(_a), liveUid: _a, ownerUid: _a, outcome: o);
      run(RestoreOutcome.success);
      expect(HiveService.instance.userBox.get('restore_last_ok_at'), '2026-12-23T01:00:00.000Z');
      run(RestoreOutcome.failed);
      expect(health.status.value.lastOkAt, DateTime.utc(2026, 12, 23, 1));
    });
    rig('the reload of B reports although it began with the boxes of A open', (r) {
      final t = r.health.begin('user-b');
      r.health.ownerChanged(null, liveUid: 'user-b');
      r.health.ownerChanged('user-b', liveUid: 'user-b');
      r.health.end(t, liveUid: 'user-b', ownerUid: 'user-b', outcome: RestoreOutcome.partial, failedOps: _ops);
      expect(r.status.issue?.uid, 'user-b');
    });
    rig('the same account again changes nothing', (r) {
      r.run(RestoreOutcome.partial);
      r.health.ownerChanged(_a, liveUid: _a);
      expect(r.status.issue, isNotNull);
      r.resume();
      expect(r.probes, 0, reason: 'the gap still runs');
    });
    rig('another account starts with its own first gap', (r) {
      r
        ..ending(RestoreOutcome.partial)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume(); // the next gap of A is 20 minutes
      r.health.ownerChanged('user-b', liveUid: 'user-b');
      r.run(RestoreOutcome.partial, uid: 'user-b', live: 'user-b', owner: 'user-b');
      r.wait(const Duration(minutes: 10));
      r.resume();
      expect(r.restores, 2);
    });
    rig('an account change clears the issue', (r) {
      r.run(RestoreOutcome.partial);
      r.health.ownerChanged(null, liveUid: null);
      expect(r.status.issue, isNull);
    });
    test('the switch keeps it silent and writes no time', () async {
      await HiveService.instance.configBox.put('disable_restore_honest_result', true);
      fakeAsync((async) {
        final r = _Rig(async)..run(RestoreOutcome.success, ops: {});
        r.run(RestoreOutcome.partial);
        expect(r.status.issue, isNull);
        expect(r.stamp, isNull);
      });
    });
  });

  group('by itself, on resume', () {
    rig('only with an issue', (r) {
      r.wait(const Duration(hours: 1));
      r.resume();
      expect(r.probes, 0);
    });
    rig('the failed reload at launch starts the first gap', (r) {
      r.run(RestoreOutcome.partial);
      r.resume();
      r.wait(const Duration(minutes: 9, seconds: 59));
      r.resume();
      expect(r.probes, 0);
      r.wait(const Duration(seconds: 1));
      r.resume();
      expect([r.probes, r.restores], [1, 1]);
    });
    rig('gaps of 10, 20, 40, 60 minutes, then 6 hours', (r) {
      r
        ..ending(RestoreOutcome.partial)
        ..run(RestoreOutcome.partial);
      var n = 0;
      for (final gap in RestoreHealth.autoGaps) {
        r.wait(gap - const Duration(seconds: 1));
        r.resume();
        expect(r.restores, n, reason: 'too early: $gap');
        r.wait(const Duration(seconds: 1));
        r.resume();
        expect(r.restores, ++n, reason: '$gap');
      }
      r.wait(const Duration(hours: 5));
      r.resume();
      expect(r.restores, n);
      r.wait(const Duration(hours: 1));
      r.resume();
      expect(r.restores, n + 1);
    });
    rig('a success starts the gaps over', (r) {
      r
        ..ending(RestoreOutcome.partial)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume()
        ..run(RestoreOutcome.success, ops: {})
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume();
      expect(r.restores, 2);
    });
    rig('ten resumes in a row give one attempt', (r) {
      r.run(RestoreOutcome.partial);
      r.wait(const Duration(minutes: 10));
      r.probe = () => Future.delayed(const Duration(seconds: 5), () => true);
      for (var i = 0; i < 10; i++) {
        r.resume();
      }
      r.wait(const Duration(seconds: 6));
      expect([r.probes, r.restores], [1, 1]);
    });
    rig('the roll moves the gap by at most 30 %', (r) {
      final early = RestoreHealth(
          clock: () => r.start.add(r.async.elapsed),
          random: () => 0,
          readLastOk: () => null,
          saveLastOk: (_) {})
        ..bind(probe: r.probe, restoreAndHeal: () async => r.restores++, busy: () => false)
        ..ownerChanged(_a, liveUid: null);
      early.end(early.begin(_a), liveUid: _a, ownerUid: _a, outcome: RestoreOutcome.failed);
      r.wait(const Duration(minutes: 6, seconds: 59));
      unawaited(early.onResumed());
      r.async.flushMicrotasks();
      expect(r.restores, 0);
      r.wait(const Duration(seconds: 1));
      unawaited(early.onResumed());
      r.async.flushMicrotasks();
      expect(r.restores, 1);
    });
    rig('asking again does not roll again; an attempt does', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 5));
      final before = r.rolls;
      for (var i = 0; i < 5; i++) {
        r.resume();
      }
      expect(r.rolls, before);
      r
        ..wait(const Duration(minutes: 5))
        ..resume();
      expect(r.rolls, before + 1);
    });
    rig('the longest roll is 13 minutes', (r) {
      r
        ..roll = 1
        ..run(RestoreOutcome.success, ops: {})
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume(); // still the first roll, 0.5: one attempt, then a roll of 1
      expect(r.restores, 1);
      r
        ..run(RestoreOutcome.success, ops: {})
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 12, seconds: 59))
        ..resume();
      expect(r.restores, 1);
      r
        ..wait(const Duration(seconds: 1))
        ..resume();
      expect(r.restores, 2);
    });
    rig('a tap does not lengthen the gap', (r) {
      r
        ..ending(RestoreOutcome.partial)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 1))
        ..tap()
        ..wait(const Duration(minutes: 10))
        ..resume();
      expect(r.restores, 2);
    });
    rig('a workout check that cannot answer means no', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..busy = null
        ..wait(const Duration(minutes: 10))
        ..resume();
      expect(r.probes, 0);
    });
    rig('not during a workout', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..busy = true
        ..wait(const Duration(minutes: 10))
        ..resume();
      expect(r.probes, 0);
    });
    rig('a clock set back does not stop it', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..skew = const Duration(hours: -3)
        ..resume();
      expect(r.restores, 1);
    });
    test('its own switch leaves the button', () async {
      await HiveService.instance.configBox.put('disable_restore_auto_retry', true);
      fakeAsync((async) {
        final r = _Rig(async)
          ..run(RestoreOutcome.partial)
          ..wait(const Duration(minutes: 10))
          ..resume();
        expect(r.probes, 0);
        r.tap();
        expect(r.restores, 1);
      });
    });
  });

  group('the server is asked first', () {
    rig('no answer: no reload, and the gap starts again', (r) {
      r
        ..probe = (() async => false)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume()
        ..wait(const Duration(minutes: 9))
        ..resume();
      expect([r.probes, r.restores], [1, 0]);
      expect(r.status.note, RestoreRetryNote.none, reason: 'nobody asked for it');
      r.wait(const Duration(minutes: 1));
      r.resume();
      expect(r.probes, 2, reason: 'a failed probe does not lengthen the gap');
    });
    rig('a tap is told', (r) {
      r
        ..probe = (() async => false)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 1))
        ..tap();
      expect(r.status.note, RestoreRetryNote.unreachable);
      expect(r.restores, 0);
      expect(r.status.retrying, isFalse);
    });
  });

  group('by hand', () {
    rig('a tap right after a try is told to wait', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..tap();
      expect(r.status.note, RestoreRetryNote.tooSoon);
      expect(r.probes, 0);
      r.wait(const Duration(seconds: 30));
      r.tap();
      expect(r.restores, 1);
    });
    rig('not in a workout, and it says so', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..busy = true
        ..wait(const Duration(minutes: 1))
        ..tap();
      expect(r.probes, 0);
      expect(r.status.note, RestoreRetryNote.inWorkout);
    });
    rig('the answer to a tap goes away by itself', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..tap()
        ..wait(const Duration(seconds: 29));
      expect(r.status.note, RestoreRetryNote.tooSoon);
      r.wait(const Duration(seconds: 1));
      expect(r.status.note, RestoreRetryNote.none);
      expect(r.status.issue, isNotNull);
    });
    rig('a clock set back does not block the button', (r) {
      r
        ..run(RestoreOutcome.partial)
        ..skew = const Duration(hours: -3)
        ..tap();
      expect(r.restores, 1);
    });
    rig('never beside a running reload, until that one is 15 minutes old', (r) {
      r.run(RestoreOutcome.partial);
      r.health.begin(_a);
      r.wait(const Duration(minutes: 14));
      r.tap();
      expect(r.status.note, RestoreRetryNote.running);
      r.resume();
      expect(r.probes, 0);
      r.wait(const Duration(minutes: 1));
      r.tap();
      expect(r.restores, 1);
    });
    rig('a reload that starts during the probe wins', (r) {
      r.run(RestoreOutcome.partial);
      r.wait(const Duration(minutes: 1));
      r.probe = () => Future.delayed(const Duration(seconds: 3), () => true);
      r.tap();
      r.health.begin(_a);
      r.wait(const Duration(seconds: 4));
      expect(r.restores, 0);
      expect(r.status.retrying, isFalse);
    });
    rig('it says so while it runs, and stops saying so when it hangs or throws', (r) {
      r.run(RestoreOutcome.partial);
      r.wait(const Duration(minutes: 1));
      r.restore = () => Completer<void>().future;
      r.tap();
      expect(r.status.retrying, isTrue);
      r.wait(const Duration(minutes: 15));
      expect(r.status.retrying, isFalse);
      r.restore = () async => throw StateError('x');
      r.wait(const Duration(minutes: 1));
      r.tap();
      expect(r.status.retrying, isFalse);
      expect(r.status.issue, isNotNull);
    });
    rig('an account change during a retry leaves the next account alone', (r) {
      r.run(RestoreOutcome.partial);
      r.wait(const Duration(minutes: 1));
      final gate = Completer<void>();
      r.restore = () => gate.future;
      r.tap();
      r.health.ownerChanged('user-b', liveUid: null);
      gate.complete();
      r.async.flushMicrotasks();
      expect(r.status.issue, isNull);
      expect(r.status.retrying, isFalse);
    });
    rig('each attempt leaves one event', (r) {
      r
        ..ending(RestoreOutcome.success)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 1))
        ..tap();
      r
        ..ending(RestoreOutcome.partial)
        ..run(RestoreOutcome.partial)
        ..wait(const Duration(minutes: 10))
        ..resume()
        ..probe = (() async => false)
        ..wait(const Duration(minutes: 20))
        ..resume()
        ..probe = (() async => throw StateError('x'))
        ..wait(const Duration(minutes: 20))
        ..resume();
      expect([for (final e in events) if (e.startsWith('restore_retry ')) e.substring(14)], [
        'trigger=manual result=restored',
        'trigger=auto result=still_incomplete',
        'trigger=auto result=unreachable',
        'trigger=auto result=threw',
      ]);
    });
  });
}
