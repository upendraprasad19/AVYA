// Plan docs/plans/scale2a-request-gate.md 2.1-2.4 on the real SyncService: one opening and one full restore against the
// stub server, with the gate and without it (the switch), counting what reaches the wire and how much of it at once.
import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:icanbefitter/core/services/backend_probe.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_coalescer.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import '../helpers/hive_test_setup.dart';
import 'sync_domain_skip_harness.dart';

/// Counts what goes over the wire and how much of it at once.
class _Wire extends http.BaseClient {
  final _inner = http.Client();
  final sent = <String>[];
  int open = 0;
  int most = 0;

  /// Answers in the server's place; null = ask the server.
  int? Function(http.BaseRequest)? answer;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent.add('${request.method} ${request.url.path.split('/v1/').last}');
    open++;
    if (open > most) most = open;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final status = answer?.call(request);
      if (status == -1) throw http.ClientException('refused', request.url);
      if (status != null) {
        return http.StreamedResponse(Stream.value(utf8.encode('{"message":"down"}')), status,
            request: request, headers: {'content-type': 'application/json'});
      }
      return await _inner.send(request);
    } finally {
      open--;
    }
  }

  int count(String what) => sent.where((s) => s.contains(what)).length;
}

void main() {
  final h = SyncHarness();
  final sync = SyncService.instance;
  final completed = <String>[];
  late _Wire wire;

  Future<void> connect({required bool gated}) async {
    wire = _Wire();
    if (!gated) {
      for (final k in ['disable_gentle_function_retry', 'disable_restore_no_fanout']) {
        await HiveService.instance.configBox.put(k, true);
      }
    }
    RequestGate.current = gated ? RequestGate(wire, random: () => 0) : null;
    final client = SupabaseClient(h.server.url, 'stub-anon-key',
        httpClient: RequestGate.current ?? wire, postgrestOptions: PostgrestClientOptions(retryEnabled: !gated));
    final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    await client.auth.setInitialSession(jsonEncode({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': kTestUserId})}.sig',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': expiry,
      'refresh_token': 'r',
      'user': {
        'id': kTestUserId,
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.coldStartBackoffsOverrideForTest = [1, 1, 1];
  }

  setUp(() async {
    await h.setUp();
    h.server.clear();
    completed.clear();
    RestoreHealth.instance.ownerChanged(null, liveUid: null);
    RestoreHealth.instance.ownerChanged(kTestUserId, liveUid: null);
    ErrorTelemetry.debugOnLogEventForTests = (op, {String? message}) {
      if (op == 'restore_completed') completed.add(message ?? '');
    };
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    SupabaseService.coldStartBackoffsOverrideForTest = null;
    RequestGate.current = null;
    sync.debugSetRestoreSettledUserIdForTest(null);
    await h.tearDown();
  });

  Future<void> history() => HiveService.instance.workoutBox
      .put('wlog_2026-12-01', {'type': 'workout_log', 'date': '2026-12-01', 'workout_name': 'Push'});
  bool singleCall(http.BaseRequest r) => r.url.path.endsWith('/restore-user-snapshot');

  test('a legacy restore: the same reads, at most 4 + 2 at once instead of all together', () async {
    await connect(gated: false);
    await sync.restoreFromCloudForUser();
    final before = (wire.sent.where((s) => s.startsWith('GET')).toSet(), wire.most);
    // A fresh phone again: a second restore of the same one reads less.
    await h.tearDown();
    await h.setUp();
    await connect(gated: true);
    final r = await sync.restoreFromCloudForUser();
    final after = (wire.sent.where((s) => s.startsWith('GET')).toSet(), wire.most);
    // ignore: avoid_print
    print('MEASURE restore: at once ${before.$2} -> ${after.$2}, kinds of read ${before.$1.length} -> ${after.$1.length}');
    expect(r.reachedEnd, isTrue, reason: '${r.error}');
    expect(after.$1, before.$1);
    expect(before.$2, greaterThan(8));
    expect(after.$2, lessThanOrEqualTo(RequestGate.restLimit + RequestGate.functionLimit));
  });

  for (final status in [500, 502, 503, 504]) {
    test('the single call answers $status, history on the phone: failed, no fan-out, one log line', () async {
      await connect(gated: true);
      await history();
      wire.answer = (r) => singleCall(r) ? status : null;
      final r = await sync.restoreFromCloudForUser();
      expect(r.outcome, RestoreOutcome.failed);
      expect(wire.count('GET workout_logs'), 0);
      expect(completed.single, allOf(contains('status=failed'), contains('path=singlecall')));
      expect(RestoreHealth.instance.status.value.issue!.whole, isTrue);
      expect(wire.count('restore-user-snapshot'), status == 500 ? 1 : 3);
    });
  }

  test('without history the small reads are still tried, through the gate', () async {
    await connect(gated: true);
    wire.answer = (r) => singleCall(r) ? 504 : null;
    final r = await sync.restoreFromCloudForUser();
    expect(r.reachedEnd, isTrue);
    expect(wire.count('GET workout_logs'), 1);
    expect(wire.most, lessThanOrEqualTo(6));
  });

  test('what ends a restore: the whole table', () {
    bool ends(Object e, {bool history = true}) => SyncService.endsRestoreWithoutFanout(e, hasLocalHistory: history);
    FunctionException f(int s) => FunctionException(status: s);
    for (final e in <Object>[TimeoutException('x'), f(408), f(429), f(500), f(503), f(546)]) {
      expect(ends(e), isTrue, reason: '$e');
      expect(ends(e, history: false), isFalse, reason: '$e');
    }
    expect(ends(f(0), history: false), isTrue);
    for (final e in <Object>[f(400), f(401), f(404), f(499), Exception('No active session. Please sign in again.')]) {
      expect(ends(e), isFalse, reason: '$e');
    }
  });

  test('nothing answers at all: failed, also without history', () async {
    await connect(gated: true);
    wire.answer = (_) => -1;
    final r = await sync.restoreFromCloudForUser();
    expect(r.outcome, RestoreOutcome.failed);
    expect(wire.count('GET workout_logs'), 0);
  });

  test('the answer is wrong, not late (404): the old path, history or not', () async {
    await connect(gated: true);
    await history();
    wire.answer = (r) => singleCall(r) ? 404 : null;
    await sync.restoreFromCloudForUser();
    expect(wire.count('GET workout_logs'), 1);
  });

  test('its switch: the fan-out is back', () async {
    await connect(gated: true);
    await HiveService.instance.configBox.put('disable_restore_no_fanout', true);
    await history();
    wire.answer = (r) => singleCall(r) ? 504 : null;
    await sync.restoreFromCloudForUser();
    expect(wire.count('GET workout_logs'), 1);
  });

  test('a server in trouble: a handful of requests for one restore', () async {
    // The same restore without the gate sent 117 (2026-12-23: the SDK's three retries of every read, times the fan-out;
    // not repeated here, it takes 80 s of real waiting).
    await connect(gated: true);
    await history();
    wire.answer = (_) => 503;
    await sync.restoreFromCloudForUser();
    expect(wire.sent.where((s) => !s.contains('client')).length, lessThanOrEqualTo(6));
  });

  test('the pushes take their turn: a burst goes out four at a time', () async {
    await connect(gated: true);
    await history();
    await sync.syncWorkoutData();
    expect(RequestGate.current!.running, 0);
    expect(wire.most, lessThanOrEqualTo(6));
  });

  test('a restore and a merged push are background work; a push asked for by hand is not', () async {
    await connect(gated: true);
    final gate = RequestGate.current!;
    wire.answer = (_) => 200;
    Future<int> placesDuring(Future<void> Function(Future<void> Function()) run) async {
      var seen = 0;
      await run(() async {
        final sent = gate.get(Uri.parse('${h.server.url}/rest/v1/x'));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        seen = gate.running;
        await sent;
      });
      return seen;
    }

    expect(await placesDuring((body) => SyncCoalescer().trigger(body)), 1);
    expect(await placesDuring((body) => RestoreFailureCollector.run({}, body)), 1);
    expect(await placesDuring((body) => body()), 0);
  });

  test('the ceiling of one op: 45 s, and 5 min behind the gate', () => fakeAsync((async) {
        Duration ended({required bool gated, bool background = true}) {
          RequestGate.current = gated ? RequestGate(_Wire()) : null;
          final from = async.elapsed;
          Duration? at;
          void run() => SyncService.applyRestoreCeiling(Completer<void>().future, enabled: true)
              .catchError((Object _) => at = async.elapsed - from);
          background ? RequestGate.background(run) : run();
          async.elapse(const Duration(minutes: 10));
          return at!;
        }

        expect(ended(gated: false), const Duration(seconds: 45));
        expect(ended(gated: true), const Duration(minutes: 5));
        expect(ended(gated: true, background: false), const Duration(seconds: 45));
      }));

  for (final (name, status) in [('503', 503), ('520', 520), ('a network error', -1), ('504', 504)]) {
    test('the real library, a read that gets $name: sent by the gate alone', () async {
      await connect(gated: true);
      wire.answer = (_) => status;
      final client = SupabaseService.instance.client;
      final sw = Stopwatch()..start();
      await expectLater(client.from('weight_logs').select().eq('user_id', kTestUserId), throwsA(isA<Exception>()));
      // This read's own requests: a background restore may send others in between.
      expect(wire.count('GET weight_logs'), status == 504 ? 1 : 3);
      expect(sw.elapsed, lessThan(const Duration(seconds: 1)), reason: "the library's own waits are 1, 2 and 4 s");
    });
  }

  test('the probe asks once, and past a full line', () async {
    await connect(gated: true);
    wire.answer = (r) => r.url.path.endsWith('/users') ? 503 : null;
    final held = [for (var i = 0; i < 6; i++) h.server.hold('full', method: 'POST')];
    final client = SupabaseService.instance.client;
    RequestGate.background(() {
      for (var i = 0; i < 6; i++) {
        unawaited(client.from('full').insert({'i': i}).then<void>((_) {}, onError: (Object _) {}));
      }
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(RequestGate.current!.waiting, 2);
    expect(await RequestGate.background(() => probeBackendWithClient(client, kTestUserId)), isFalse);
    expect(wire.count('GET users'), 1);
    expect(held, hasLength(6));
    h.server.releaseAllHolds();
    while (RequestGate.current!.running > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });

  test('what wakes the screens is not background work', () async {
    await connect(gated: true);
    final gate = RequestGate.current!;
    Object? seen;
    void listener() => unawaited(gate.get(Uri.parse('${h.server.url}/rest/v1/x')).then((_) => seen = 'done'));
    sync.restoreCompletedTick.addListener(listener);
    addTearDown(() => sync.restoreCompletedTick.removeListener(listener));
    wire.answer = (_) => 200;
    RequestGate.background(sync.bumpRestoreCompleted);
    expect(gate.running, 0);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(seen, 'done');
  });

  group('which function may be sent again', () {
    test('the classes', () {
      Map<FunctionRetryKind, List<String>> by(List<String> names) {
        final m = <FunctionRetryKind, List<String>>{};
        for (final n in names) {
          (m[SupabaseService.functionRetryKind(n)] ??= []).add(n);
        }
        return m;
      }

      const names = [
        'daily-snapshot', 'restore-user-snapshot', 'verify-subscription', 'get-community-review-items',
        'progress-review', //
        'create-razorpay-order', 'redeem-referral', 'delete-account', 'weekly-report', 'log-client-error',
        'verify-payment', 'ai-proxy', 'ai-media-proxy', 'something-new',
      ];
      expect(by(names), {
        FunctionRetryKind.gentle: names.sublist(0, 5),
        FunctionRetryKind.never: names.sublist(5, 10),
        FunctionRetryKind.coldStart: names.sublist(10),
      });
    });
    Future<int> sends(String name, {int status = 503}) async {
      wire.sent.clear();
      wire.answer = (_) => status;
      await expectLater(SupabaseService.instance.callFunction(name), throwsA(isA<FunctionException>()));
      return wire.sent.length;
    }

    test('gentle: twice again; never: once; the rest: three times again', () async {
      await connect(gated: false);
      await HiveService.instance.configBox.clear();
      expect(await sends('daily-snapshot'), 3);
      expect(await sends('redeem-referral'), 1);
      expect(await sends('verify-payment'), 4);
      expect(await sends('daily-snapshot', status: 500), 1);
    });
    test('gentle calls stop when the budget is gone', () async {
      await connect(gated: true);
      expect(await sends('daily-snapshot'), 3);
      expect(await sends('daily-snapshot'), 2);
      expect(await sends('daily-snapshot'), 1);
    });
    test('the switch: as before', () async {
      await connect(gated: false);
      expect(await sends('daily-snapshot'), 4);
      expect(await sends('redeem-referral'), 4);
    });
  });

  test('the gate starts unless its switch is set', () async {
    expect(RequestGate.start(liveToken: () => null), same(RequestGate.current));
    expect(RequestGate.current, isNotNull);
    await HiveService.instance.configBox.put(RequestGate.disableKey, true);
    expect(RequestGate.start(liveToken: () => null), isNull);
    expect(RequestGate.current, isNull);
  });
}
