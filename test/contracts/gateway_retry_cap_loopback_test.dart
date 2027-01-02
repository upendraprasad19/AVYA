// test/contracts/gateway_retry_cap_loopback_test.dart
//
// OI-428 (docs/plans/ai-gateway-retry-no-double-spend.md, 3.4 and 3.7): the
// client half, run for real. Each test drives a REAL object (the three
// notifiers and the custom food estimator's default caller) over real HTTP
// against a loopback server that answers a script, so what is measured is what
// the server would see: how many `ai-proxy` requests one tap makes, what id
// they carry, and how long the one re-send waits.
//
// WRITER of the contract: `GatewayRetryPlan.forTap` (the id, the cap) and
// `SupabaseService.retryColdStart` (the cap, the handler-answered stop, the last
// ladder step). READERS here: the four call sites, through their real objects.
//
// Mutants (each reddens a test below): the id minted per send; the id missing at
// one site; the cap dropped (four sends); the handler's own answer re-sent; the
// re-send waiting the FIRST step; a 409 logged as a bug; the local switch
// ignored.
//
// Only `/functions/v1/ai-proxy` requests are counted: every failure path posts
// `log-client-error` through the same loopback server, so the telemetry seams
// are set and the count filters by path.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/function_call_timeout.dart';
import 'package:icanbefitter/core/services/gateway_retry_plan.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/request_id.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/custom_food_estimator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

class _Answer {
  const _Answer(this.status, this.body, {this.json = true, this.delayMs = 0});
  final int status;
  final String body;
  final bool json;
  // OI-649: answers after this long (a slow server, for the call time limit).
  final int delayMs;
}

/// What a gateway answers when it, not the handler, fails: no `error` key.
const _gateway502 = _Answer(502, '{"message":"bad gateway","code":"UPSTREAM"}');

/// What `ai-proxy`'s own `err()` writes.
_Answer _handler(int status, [String message = 'Food analysis failed']) =>
    _Answer(status, jsonEncode({'error': message}));

_Answer _conflict(String code) =>
    _Answer(409, jsonEncode({'error': 'x', 'code': code}));

final _foodOk = _Answer(
    200,
    jsonEncode({
      'meal_name': 'Dal',
      'items': [
        {
          'name': 'Dal',
          'quantity': '1 katori',
          'calories': 120,
          'protein': 6,
          'carbs': 15,
          'fat': 3,
          'fiber': 4,
        },
      ],
    }));

final _scanOk = _Answer(
    200, jsonEncode({'meal_name': 'Thali', 'items': <Object>[]}));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late List<_Answer> script;
  late List<Map<String, dynamic>> bodies;
  late List<DateTime> times;
  late List<String> events;
  late List<String> nonFatal;

  setUp(() async {
    await nwsTestSetup();
    // The local switch tests write the config box; the shared setup leaves it
    // closed.
    if (!Hive.isBoxOpen('configBox')) await Hive.openBox('configBox');
    HttpOverrides.global = null;
    bodies = [];
    times = [];
    events = [];
    nonFatal = [];
    script = [];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {String? message}) => events.add(op);
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, s, {required String reason, Map<String, String>? extra}) =>
            nonFatal.add(reason);
    // Distinct entries: a re-send that waits the FIRST step is told apart from
    // one that waits the LAST. The real ladder is 2 s, 6 s, 12 s.
    SupabaseService.coldStartBackoffsOverrideForTest = [10, 20, 300];
    AiBreakdownNotifier.resetCircuitBreakerForTests();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      if (req.uri.path.endsWith('/functions/v1/ai-proxy')) {
        bodies.add(jsonDecode(raw) as Map<String, dynamic>);
        times.add(DateTime.now());
        final index = bodies.length - 1;
        final a = script[index < script.length ? index : script.length - 1];
        if (a.delayMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: a.delayMs));
        }
        req.response.statusCode = a.status;
        req.response.headers.contentType =
            a.json ? ContentType.json : ContentType.text;
        req.response.write(a.body);
      } else {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write('{"ok":true}');
      }
      await req.response.close();
    });
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'stub-anon-key');
    final expiresAt =
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000;
    await client.auth.setInitialSession(jsonEncode(<String, dynamic>{
      'access_token': 'stub-access-token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': expiresAt,
      'refresh_token': 'stub-refresh-token',
      'user': <String, dynamic>{
        'id': 'stub-user-id',
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
    SupabaseService.clientOverrideForTest = client;
  });

  tearDown(() async {
    SupabaseService.clientOverrideForTest = null;
    SupabaseService.coldStartBackoffsOverrideForTest = null;
    debugDefaultFunctionTimeoutForTest = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    await server.close(force: true);
    await nwsTestTeardown();
  });

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  Future<AiBreakdownData> food(ProviderContainer c) async {
    await c
        .read(aiBreakdownProvider.notifier)
        .analyse('dal and rice')
        .timeout(const Duration(seconds: 20));
    final state = c.read(aiBreakdownProvider);
    expect(state, isA<AiBreakdownData>());
    return state!;
  }

  Future<ScanMealState> scan(ProviderContainer c) async {
    await c
        .read(scanMealProvider.notifier)
        .scanImage([1, 2, 3, 4])
        .timeout(const Duration(seconds: 20));
    return c.read(scanMealProvider);
  }

  Future<CartAuditorState> cart(ProviderContainer c) async {
    await c
        .read(cartAuditorProvider.notifier)
        .analyseCart([1, 2, 3, 4])
        .timeout(const Duration(seconds: 20));
    return c.read(cartAuditorProvider);
  }

  void expectSameValidId() {
    final ids = bodies.map((b) => b['client_request_id']).toList();
    expect(ids.first, isA<String>());
    expect(kClientRequestIdPattern.hasMatch(ids.first as String), isTrue);
    expect(ids.toSet(), hasLength(1),
        reason: 'one tap = one id on EVERY send (a mutant minting per send '
            'reddens here)');
  }

  group('food text (AiBreakdownNotifier.analyse)', () {
    test('OI-649: a call the server answers too late ends at its time limit '
        'with the "took too long" copy, ONE send', () async {
      debugDefaultFunctionTimeoutForTest = const Duration(milliseconds: 250);
      script = [_Answer(200, _foodOk.body, delayMs: 1500)];
      final state = await food(container());
      expect(state.error, kFoodAiTimeoutCopy);
      expect(state.error, isNot(contains('clearer description')));
      expect(bodies, hasLength(1), reason: 'a timeout is never re-sent');
    });

    test('a gateway 502 then 200: two sends, ONE id, the re-send waits the LAST '
        'step', () async {
      script = [_gateway502, _foodOk];
      final data = await food(container());
      expect(bodies, hasLength(2));
      expectSameValidId();
      expect(times[1].difference(times[0]).inMilliseconds, greaterThanOrEqualTo(290),
          reason: 'the one re-send waits the last ladder step (300 ms here), '
              'never the first (10 ms)');
      expect(data.error, isNull);
      expect(data.items, isNotEmpty);
    });

    test('two gateway 502: exactly two sends, then the error; the cap event is '
        'logged', () async {
      script = [_gateway502];
      final data = await food(container());
      expect(bodies, hasLength(2), reason: 'the old ladder sent four');
      expect(data.error, isNotNull);
      expect(events, contains('edge_function_retry_cap_reached'));
    });

    test('the handler\'s own 502 is never re-sent', () async {
      script = [_handler(502)];
      final data = await food(container());
      expect(bodies, hasLength(1));
      expect(data.error, isNotNull);
      expect(events, isNot(contains('edge_function_retry_cap_reached')));
    });

    test('the handler\'s own 500 is never re-sent (retryOn500 is spent)',
        () async {
      script = [_handler(500, 'Internal server error')];
      await food(container());
      expect(bodies, hasLength(1));
    });

    test('a shape-less 500 (no JSON body) IS re-sent once', () async {
      script = [const _Answer(500, 'upstream said no', json: false)];
      await food(container());
      expect(bodies, hasLength(2));
    });

    // OI-428 B-pass (client seat, P2): the other gateway statuses, and a 429.
    for (final status in [503, 504]) {
      test('the handler\'s own $status is never re-sent', () async {
        script = [_handler(status)];
        final data = await food(container());
        expect(bodies, hasLength(1));
        expect(data.error, isNotNull);
        expect(events, isNot(contains('edge_function_retry_cap_reached')));
      });

      test('a gateway $status (an HTML body) is re-sent exactly once', () async {
        script = [_Answer(status, '<html>gateway</html>', json: false)];
        final data = await food(container());
        expect(bodies, hasLength(2));
        expect(data.error, isNotNull);
        expect(events, contains('edge_function_retry_cap_reached'));
      });
    }

    test('a 429 is never re-sent and is not a gateway outage', () async {
      script = [_handler(429, 'Daily food analysis limit reached (10/day). Try again tomorrow.')];
      final data = await food(container());
      expect(bodies, hasLength(1));
      expect(data.error, isNotNull);
      expect(events, isNot(contains('edge_function_retry_cap_reached')));
    });

    test('a 409 in_progress / refused is never re-sent and reads its own copy',
        () async {
      for (final code in ['in_progress', 'refused']) {
        bodies.clear();
        script = [_conflict(code)];
        final data = await food(container());
        expect(bodies, hasLength(1));
        expect(data.error,
            code == 'in_progress' ? contains('Still working') : contains('no longer available'));
      }
    });

    test('the local switch set: no id, no cap, the old four sends', () async {
      await HiveService.instance.configBox
          .put(GatewayRetryFlags.disableKey, true);
      addTearDown(() => HiveService.instance.configBox
          .delete(GatewayRetryFlags.disableKey));
      script = [_gateway502];
      await food(container());
      expect(bodies, hasLength(4));
      expect(bodies.every((b) => !b.containsKey('client_request_id')), isTrue);
    });
  });

  group('scan (ScanMealNotifier.scanImage)', () {
    test('a gateway 502 then 200: two sends, ONE id, a result and no error',
        () async {
      script = [_gateway502, _scanOk];
      final s = await scan(container());
      expect(bodies, hasLength(2));
      expect(bodies.first['type'], 'scan_meal');
      expectSameValidId();
      expect(s.error, isNull);
      expect(s.result, isNotNull);
    });

    test('the handler\'s own 502 is never re-sent and IS a bug row', () async {
      script = [_handler(502, 'Image analysis failed')];
      final s = await scan(container());
      expect(bodies, hasLength(1));
      expect(s.error, isNotNull);
      expect(nonFatal, ['scan_meal_notifier_scan_image']);
    });

    test('a 409 has its own copy and writes no bug row', () async {
      script = [_conflict('in_progress')];
      final s = await scan(container());
      expect(bodies, hasLength(1));
      expect(s.error, contains('Still working'));
      expect(nonFatal, isEmpty);
    });

    test('two gateway 502: exactly two sends', () async {
      script = [_gateway502];
      await scan(container());
      expect(bodies, hasLength(2));
    });

    test('a 429 is never re-sent', () async {
      script = [_handler(429, 'Daily vision analysis limit reached. Try again tomorrow.')];
      final sc = await scan(container());
      expect(bodies, hasLength(1));
      expect(sc.error, isNotNull);
    });

    for (final status in [503, 504]) {
      test('the handler\'s own $status is never re-sent', () async {
        script = [_handler(status, 'Image analysis failed')];
        await scan(container());
        expect(bodies, hasLength(1));
      });
    }
  });

  group('cart (CartAuditorNotifier.analyseCart)', () {
    test('a gateway 502 then 200: two sends, ONE id, a result and no error',
        () async {
      script = [_gateway502, _scanOk];
      final s = await cart(container());
      expect(bodies, hasLength(2));
      expect(bodies.first['type'], 'cart_auditor');
      expectSameValidId();
      expect(s.error, isNull);
      expect(s.result, isNotNull);
    });

    test('the handler\'s own 502 is never re-sent', () async {
      script = [_handler(502, 'Cart analysis failed')];
      await cart(container());
      expect(bodies, hasLength(1));
    });

    test('a 409 has its own copy and writes no bug row', () async {
      script = [_conflict('refused')];
      final s = await cart(container());
      expect(s.error, contains('no longer available'));
      expect(nonFatal, isEmpty);
    });
  });

  group('the custom food estimator (default caller)', () {
    test('a gateway 502 then 200: two sends, ONE id from the minter', () async {
      script = [_gateway502, _foodOk];
      final r = await CustomFoodEstimator(
        requestIdMinter: () => 'req_0123456789abcdef0123',
      ).estimate('Dal (1 katori, 100 g)', amount: 100);
      expect(r, isA<EstimateOk>());
      expect(bodies, hasLength(2));
      expect(bodies.map((b) => b['client_request_id']).toSet(),
          {'req_0123456789abcdef0123'});
    });

    test('the handler\'s own 502 is never re-sent', () async {
      script = [_handler(502)];
      final r = await CustomFoodEstimator().estimate('Dal (1 katori, 100 g)',
          amount: 100);
      expect(r, isA<EstimateFailed>());
      expect(bodies, hasLength(1));
    });

    test('the local switch set: no id and the old four sends', () async {
      await HiveService.instance.configBox
          .put(GatewayRetryFlags.disableKey, true);
      addTearDown(() => HiveService.instance.configBox
          .delete(GatewayRetryFlags.disableKey));
      script = [_gateway502];
      await CustomFoodEstimator().estimate('Dal (1 katori, 100 g)', amount: 100);
      expect(bodies, hasLength(4));
      expect(bodies.every((b) => !b.containsKey('client_request_id')), isTrue);
    });
  });

  test('each id is a fresh one per tap (two taps, two ids)', () async {
    script = [_foodOk];
    final c = container();
    await food(c);
    await food(c);
    expect(bodies, hasLength(2));
    expect(bodies[0]['client_request_id'],
        isNot(bodies[1]['client_request_id']));
  });
}
