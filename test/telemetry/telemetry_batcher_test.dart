// Plan scale1-telemetry-batching 3.2: the batch queue's rules.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batcher.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_event_kinds.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// A box with Hive's rule: a put is readable at once, before its future ends.
class _MemoryBox extends Fake implements Box<dynamic> {
  final data = <dynamic, dynamic>{};
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, dynamic value) async => data[key] = value;
}

class _Rig {
  _Rig(this.async, {_MemoryBox? box}) : box = box ?? _MemoryBox() {
    batcher = TelemetryBatcher(
      box: () => this.box,
      enabled: () => enabled,
      liveUserId: () => uid,
      hasFreshToken: () async => token,
      send: (rows) {
        sends.add(rows);
        return onSend(rows);
      },
      sendRefusalNotice: (code) async => notices.add(code),
      isHighPriority: (op) => op.startsWith('crash_'),
      clean: (s) => s,
      onInternalError: (e, _) => internal.add(e),
      fullLogging: () => false,
      now: () => DateTime.utc(2026, 12, 21, 6).add(async.elapsed).add(skew),
    );
  }

  final FakeAsync async;
  final _MemoryBox box;
  late final TelemetryBatcher batcher;
  final sends = <List<Map<String, dynamic>>>[];
  final notices = <String>[];
  final internal = <Object>[];
  Future<void> Function(List<Map<String, dynamic>>) onSend = (_) async {};
  bool enabled = true;
  bool token = true;
  String? uid = 'user-a';
  Duration skew = Duration.zero;

  bool offer(String op,
          {TelemetryKind kind = TelemetryKind.product, String message = 'm'}) =>
      batcher.offer(
        opType: op,
        kind: kind,
        errorCode: 'event',
        message: message,
        retryCount: 0,
        clientVersion: '1.0.0',
        platform: 'android',
      );

  void flush({bool force = false}) {
    unawaited(batcher.flush(force: force));
    async.flushMicrotasks();
  }

  Map get state => (box.data[TelemetryBatcher.storageKey] as Map?) ?? {};
  List<Map> get queued => ((state['entries'] as List?) ?? []).cast<Map>();
  List<String> ops(int i) => [for (final r in sends[i]) r['op_type'] as String];
}

void _run(void Function(_Rig r) body) => fakeAsync((async) {
      final r = _Rig(async);
      body(r);
      r.batcher.dispose();
      expect(r.internal, isEmpty);
    });

Never _refuse(String code) => throw PostgrestException(message: 'x', code: code);

void main() {
  test('two offers in one tick both survive', () => _run((r) {
        r
          ..offer('a')
          ..offer('b');
        expect(r.queued.map((e) => e['op_type']), ['a', 'b']);
      }));

  test('a timer that fires while switched off does not block later ones', () => _run((r) {
        r.offer('a', kind: TelemetryKind.error);
        r.offer('p');
        r.enabled = false;
        r.async.elapse(const Duration(minutes: 16));
        expect(r.sends, isEmpty);
        r.enabled = true;
        r.offer('b', kind: TelemetryKind.error);
        r.async.elapse(const Duration(seconds: 31));
        expect(r.sends, hasLength(1));
        expect(r.ops(0), ['a', 'p', 'b']);
      }));

  test('sign-out waits at most 2 s for a hung send', () => _run((r) {
        final hung = Completer<void>();
        r.onSend = (_) => hung.future;
        r.offer('a');
        var done = false;
        unawaited(r.batcher.flushBeforeWipe().then((_) => done = true));
        r.async.elapse(const Duration(milliseconds: 1900));
        expect(r.sends, hasLength(1));
        expect(done, isFalse);
        r.async.elapse(const Duration(milliseconds: 200));
        expect(done, isTrue);
        hung.complete();
        r.async.flushMicrotasks();
      }));

  test('a failure is filed under the account it happened to', () => _run((r) {
        r.uid = 'user-b';
        r.batcher.offer(
          opType: 'late',
          kind: TelemetryKind.error,
          errorCode: 'E',
          message: null,
          retryCount: 0,
          clientVersion: '1',
          platform: 'web',
          uid: 'user-a',
        );
        r.async.elapse(const Duration(minutes: 1));
        expect(r.queued.single['uid'], 'user-a');
        expect(r.sends, isEmpty);
        r.uid = 'user-a';
        r.flush(force: true);
        expect(r.sends.single.single['user_id'], 'user-a');
      }));

  test('50 entries go as one send', () => _run((r) {
        for (var i = 0; i < 50; i++) {
          r.offer('op$i');
        }
        r.async.elapse(const Duration(seconds: 1));
        expect(r.sends, hasLength(1));
        expect(r.sends.single, hasLength(50));
        expect(r.queued, isEmpty);
      }));

  test('a second full batch waits for the 5 s floor', () => _run((r) {
        for (var i = 0; i < 50; i++) {
          r.offer('op$i');
        }
        r.async.elapse(const Duration(seconds: 1));
        for (var i = 0; i < 50; i++) {
          r.offer('op$i');
        }
        r.async.elapse(const Duration(seconds: 3));
        expect(r.sends, hasLength(1));
        r.async.elapse(const Duration(seconds: 2));
        expect(r.sends, hasLength(2));
      }));

  test('product waits 15 min; an error does not wait behind it', () => _run((r) {
        r.offer('p');
        r.async.elapse(const Duration(minutes: 14));
        expect(r.sends, isEmpty);
        r.async.elapse(const Duration(minutes: 1));
        expect(r.sends, hasLength(1));

        r
          ..offer('p')
          ..offer('e', kind: TelemetryKind.error);
        r.async.elapse(const Duration(seconds: 29));
        expect(r.sends, hasLength(1));
        r.async.elapse(const Duration(seconds: 1));
        expect(r.ops(1), ['p', 'e']);
      }));

  test('per name: keeps the first and the newest, counts the drop', () => _run((r) {
        for (var i = 0; i < 25; i++) {
          r.offer('loop', message: '$i');
        }
        final kept = r.queued.map((e) => e['error_message']).toList();
        expect(kept, hasLength(TelemetryBatcher.maxPerOpType));
        expect(kept.first, '0');
        expect(kept.last, '24');
        expect(r.state['dropped'], 5);
      }));

  test('over 200, product goes before error', () => _run((r) {
        r.token = false;
        r.offer('err0', kind: TelemetryKind.error);
        r.offer('prod');
        for (var i = 1; i < 200; i++) {
          r.offer('err$i', kind: TelemetryKind.error);
        }
        final ops = r.queued.map((e) => e['op_type']).toList();
        expect(ops, hasLength(TelemetryBatcher.maxEntries));
        expect(ops, isNot(contains('prod')));
        expect(ops.first, 'err0');
        r.offer('err200', kind: TelemetryKind.error);
        expect(r.queued.first['op_type'], 'err1');
      }));

  test('64 KB cap', () => _run((r) {
        for (var i = 0; i < 40; i++) {
          r.offer('op$i', message: 'x' * 2000);
        }
        expect(r.queued.length, inInclusiveRange(20, 35));
        expect(r.queued.last['op_type'], 'op39');
        expect(r.state['dropped'], 40 - r.queued.length);
      }));

  test('budgets drop, count, and still report "taken"', () => _run((r) {
        r.box.data[TelemetryBatcher.storageKey] = {
          'entries': [],
          'day': '2026-12-21',
          'used': TelemetryBatcher.dailyBudget,
          'used_high': TelemetryBatcher.dailyHighPriorityBudget - 1,
        };
        expect(r.offer('p'), isTrue);
        expect(r.queued, isEmpty);
        expect(r.state['dropped'], 1);
        expect(r.offer('crash_x'), isTrue);
        expect(r.queued, hasLength(1));
        expect(r.offer('crash_x'), isTrue);
        expect(r.queued, hasLength(1));
        r.flush();
        expect(r.ops(0), ['crash_x', TelemetryBatcher.droppedOpType]);
        expect(r.sends[0].last['error_message'], 'count=2');
        r.async.elapse(const Duration(days: 1));
        r.offer('p');
        expect(r.queued, hasLength(1));
      }));

  test('entries older than 7 days are dropped and counted', () => _run((r) {
        r
          ..token = false
          ..offer('old');
        r.skew = const Duration(days: 8);
        r
          ..token = true
          ..offer('new')
          ..flush();
        expect(r.ops(0), ['new', TelemetryBatcher.droppedOpType]);
      }));

  test('a lost reply sends the same ids again', () => _run((r) {
        r.onSend = (_) => Completer<void>().future;
        r
          ..offer('a')
          ..flush();
        r.async.elapse(TelemetryBatcher.sendTimeout);
        expect(r.queued, hasLength(1));
        r.onSend = (_) async {};
        r.async.elapse(TelemetryBatcher.firstBackoff);
        expect(r.sends, hasLength(2));
        expect(r.sends[1].single['id'], r.sends[0].single['id']);
        expect(r.queued, isEmpty);
      }));

  test('one bad row is isolated; the others arrive', () => _run((r) {
        final arrived = <String>{};
        r.onSend = (rows) async {
          if (rows.any((e) => e['op_type'] == 'bad')) _refuse('22P02');
          arrived.addAll(rows.map((e) => e['op_type'] as String));
        };
        for (var i = 0; i < 20; i++) {
          r.offer(i == 7 ? 'bad' : 'op$i');
        }
        r.flush();
        expect(r.sends.length,
            lessThanOrEqualTo(TelemetryBatcher.maxRequestsPerFlush));
        r.async.elapse(const Duration(hours: 1));
        expect(arrived.length, greaterThanOrEqualTo(19));
        expect(arrived, isNot(contains('bad')));
        expect(r.queued.where((e) => e['op_type'] == 'bad'), isEmpty);
      }));

  for (final code in ['42501', '42703', 'PGRST204', 'PGRST301', '403', '503']) {
    test('$code keeps the queue', () => _run((r) {
          r.onSend = (_) async => _refuse(code);
          r
            ..offer('a')
            ..flush();
          expect(r.queued, hasLength(1));
          expect(r.sends, hasLength(1));
        }));
  }

  test('23503 discards only that user', () => _run((r) {
        r
          ..offer('a')
          ..uid = 'user-b'
          ..offer('b')
          ..onSend = ((_) async => _refuse('23503'))
          ..flush();
        expect(r.queued.map((e) => e['uid']), ['user-a']);
      }));

  test('three refusals send one notice a day; an outage sends none', () => _run((r) {
        r.onSend = (_) async => _refuse('42501');
        r.offer('a');
        for (var i = 0; i < 6; i++) {
          r.flush(force: true);
        }
        expect(r.notices, ['42501']);
      }));

  test('an outage is not a refusal', () => _run((r) {
        r.onSend = (_) async => _refuse('503');
        r.offer('a');
        for (var i = 0; i < 6; i++) {
          r.flush(force: true);
        }
        expect(r.notices, isEmpty);
      }));

  test('a backoff doubles and new errors do not shorten it', () => _run((r) {
        r.onSend = (_) async => throw TimeoutException('x');
        r
          ..offer('a')
          ..flush();
        r.async.elapse(const Duration(seconds: 30));
        expect(r.sends, hasLength(2));
        r.offer('e', kind: TelemetryKind.error);
        r.async.elapse(const Duration(seconds: 59));
        expect(r.sends, hasLength(2));
        r.async.elapse(const Duration(seconds: 1));
        expect(r.sends, hasLength(3));
      }));

  test('no token: nothing is sent, nothing is lost', () => _run((r) {
        r
          ..token = false
          ..offer('a')
          ..flush();
        expect(r.sends, isEmpty);
        expect(r.queued, hasLength(1));
      }));

  test("another account's entries stay, and arm no timer", () => _run((r) {
        r
          ..offer('a')
          ..uid = 'user-b'
          ..flush();
        r.async.elapse(const Duration(hours: 2));
        expect(r.sends, isEmpty);
        expect(r.async.pendingTimers, isEmpty);
        expect(r.queued, hasLength(1));
      }));

  test('an error queued during a flush survives and is sent', () => _run((r) {
        r.onSend = (rows) async {
          if (r.sends.length == 1) {
            await Future<void>.delayed(const Duration(seconds: 1));
            r.offer('late', kind: TelemetryKind.error);
          }
        };
        r
          ..offer('a')
          ..flush();
        r.async.elapse(const Duration(seconds: 40));
        expect(r.sends, hasLength(2));
        expect(r.ops(1), ['late']);
      }));

  test('a forced flush waits for the running one and then for its own', () => _run((r) {
        final first = Completer<void>();
        r.onSend = (_) => r.sends.length == 1 ? first.future : Future.value();
        r
          ..offer('a')
          ..flush();
        var done = false;
        r.offer('b');
        unawaited(r.batcher.flush(force: true).then((_) => done = true));
        r.async.flushMicrotasks();
        expect(done, isFalse);
        first.complete();
        r.async.flushMicrotasks();
        expect(done, isTrue);
        expect(r.queued, isEmpty);
      }));

  test('a restart keeps the queue', () => fakeAsync((async) {
        final box = _MemoryBox();
        final a = _Rig(async, box: box)..offer('a');
        a.batcher.dispose();
        final b = _Rig(async, box: box)..flush();
        expect(b.ops(0), ['a']);
        b.batcher.dispose();
      }));

  test('off or signed out: not taken', () => _run((r) {
        r.enabled = false;
        expect(r.offer('a'), isFalse);
        r
          ..enabled = true
          ..uid = null;
        expect(r.offer('a'), isFalse);
        expect(r.queued, isEmpty);
      }));
}
