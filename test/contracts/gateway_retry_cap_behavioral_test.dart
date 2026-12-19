// test/contracts/gateway_retry_cap_behavioral_test.dart
//
// OI-428 (docs/plans/ai-gateway-retry-no-double-spend.md, 3.4 and 3.7): the
// re-send cap and the handler-answered predicate at `retryColdStart` level, with
// a mock invoker. The call sites and the real HTTP are in
// `gateway_retry_cap_loopback_test.dart`.
//
// Mutants (each reddens a test below): the cap read as a count of schedule
// entries from the wrong end; the one re-send waiting the FIRST step; the
// predicate true for a relay exception, a decoded-string body or a non-String
// `error`; the stop event logged for a handler-answered answer or for status 0;
// the cap check after the sleep.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/gateway_retry_plan.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<String> events;
  setUp(() {
    events = [];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {String? message}) => events.add(op);
  });
  tearDown(() => ErrorTelemetry.debugOnLogEventForTests = null);

  group('isHandlerAnswered', () {
    bool answered(FunctionException e) => SupabaseService.isHandlerAnswered(e);

    test('the table', () {
      expect(
          answered(const FunctionException(
              status: 502, details: {'error': 'Food analysis failed'})),
          isTrue);
      expect(
          answered(const FunctionsHttpException(
              status: 500, details: {'error': 'x', 'request_id': 'ab12cd34'})),
          isTrue);
      // a gateway / boot / timeout body: `message` and `code`, no `error`
      expect(
          answered(const FunctionException(
              status: 503,
              details: {'code': 'BOOT_ERROR', 'message': 'Function failed'})),
          isFalse);
      expect(
          answered(const FunctionException(
              status: 502, details: {'message': 'bad gateway'})),
          isFalse);
      // a Map whose `error` is not a String
      expect(
          answered(const FunctionException(
              status: 502, details: {'error': {'a': 1}})),
          isFalse);
      expect(answered(const FunctionException(status: 502, details: {'error': 5})),
          isFalse);
      // not a Map at all: text, HTML, a JSON TEXT (the package decodes real
      // JSON; a String that merely looks like it is a platform body), empty, null
      expect(answered(const FunctionException(status: 502, details: 'oops')),
          isFalse);
      expect(
          answered(const FunctionException(
              status: 502, details: '<html>502</html>')),
          isFalse);
      expect(
          answered(const FunctionException(
              status: 502, details: '{"error":"x"}')),
          isFalse);
      expect(answered(const FunctionException(status: 502, details: '')),
          isFalse);
      expect(answered(const FunctionException(status: 502)), isFalse);
      // a relay error is by definition not the function's own answer
      expect(
          answered(const FunctionsRelayException(
              status: 502, details: {'error': 'x'})),
          isFalse);
    });
  });

  group('retryColdStart with maxColdStartRetries', () {
    test('a gateway-shaped 502 twice: two sends, then it rethrows; the cap '
        'event is logged once', () async {
      var n = 0;
      await expectLater(
        SupabaseService.retryColdStart(() async {
          n++;
          throw const FunctionException(
              status: 502, details: {'message': 'bad gateway'});
        },
            functionName: 'ai-proxy',
            backoffsMs: const [1, 1, 1],
            maxColdStartRetries: 1),
        throwsA(isA<FunctionException>()),
      );
      expect(n, 2);
      expect(events.where((e) => e == 'edge_function_retry_cap_reached'),
          hasLength(1));
    });

    test('a cap of 1 then success on the re-send: two sends, no cap event',
        () async {
      var n = 0;
      final r = await SupabaseService.retryColdStart(() async {
        n++;
        if (n == 1) {
          throw const FunctionException(status: 504, details: 'timeout');
        }
        return FunctionResponse(status: 200, data: {'ok': true});
      }, functionName: 'ai-proxy', backoffsMs: const [1, 1, 1], maxColdStartRetries: 1);
      expect(r.status, 200);
      expect(n, 2);
      expect(events, isNot(contains('edge_function_retry_cap_reached')));
    });

    test('the one re-send waits the LAST schedule entry, not the first',
        () async {
      var n = 0;
      final times = <DateTime>[];
      try {
        await SupabaseService.retryColdStart(() async {
          n++;
          times.add(DateTime.now());
          throw const FunctionException(status: 502, details: 'x');
        }, functionName: 'ai-proxy', backoffsMs: const [10, 20, 300], maxColdStartRetries: 1);
      } on FunctionException {
        // expected
      }
      expect(n, 2);
      expect(times[1].difference(times[0]).inMilliseconds,
          greaterThanOrEqualTo(290));
    });

    test('a handler-answered 502, 503, 504 and 500 is thrown at once, with and '
        'without retryOn500, and logs no cap event', () async {
      for (final status in [500, 502, 503, 504]) {
        var n = 0;
        await expectLater(
          SupabaseService.retryColdStart(() async {
            n++;
            throw FunctionException(
                status: status, details: const {'error': 'handler said so'});
          },
              functionName: 'ai-proxy',
              backoffsMs: const [1, 1, 1],
              retryOn500: true,
              maxColdStartRetries: 1),
          throwsA(isA<FunctionException>()),
        );
        expect(n, 1, reason: 'status $status');
      }
      expect(events, isNot(contains('edge_function_retry_cap_reached')));
    });

    test('a shape-less 500 under retryOn500 is re-sent once, then thrown',
        () async {
      var n = 0;
      await expectLater(
        SupabaseService.retryColdStart(() async {
          n++;
          throw const FunctionException(status: 500, details: 'upstream');
        },
            functionName: 'ai-proxy',
            backoffsMs: const [1, 1, 1],
            retryOn500: true,
            maxColdStartRetries: 1),
        throwsA(isA<FunctionException>()),
      );
      expect(n, 2);
    });

    test('status 0 (a transport failure) is never re-sent and logs no cap '
        'event', () async {
      var n = 0;
      await expectLater(
        SupabaseService.retryColdStart(() async {
          n++;
          throw const FunctionsFetchException(details: 'socket');
        },
            functionName: 'ai-proxy',
            backoffsMs: const [1, 1, 1],
            maxColdStartRetries: 1),
        throwsA(isA<FunctionException>()),
      );
      expect(n, 1);
      expect(events, isNot(contains('edge_function_retry_cap_reached')));
    });

    test('a cap larger than the schedule is the whole schedule; null is the '
        'old schedule; a cap of 0 sends once', () async {
      for (final (cap, expected) in [(9, 4), (null, 4), (0, 1)]) {
        var n = 0;
        try {
          await SupabaseService.retryColdStart(() async {
            n++;
            throw const FunctionException(status: 502, details: 'x');
          }, functionName: 'ai-proxy', backoffsMs: const [1, 1, 1], maxColdStartRetries: cap);
        } on FunctionException {
          // expected
        }
        expect(n, expected, reason: 'cap $cap');
      }
    });

    test('the storage-race re-send is untouched by the cap', () async {
      var n = 0;
      final r = await SupabaseService.retryColdStart(() async {
        n++;
        if (n == 1) {
          throw const FunctionException(
              status: 400, details: {'error_type': 'storage', 'error': 'x'});
        }
        return FunctionResponse(status: 200, data: {'ok': true});
      },
          functionName: 'ai-media-proxy',
          backoffsMs: const [1],
          storageRaceBackoffsMs: const [1, 1],
          maxColdStartRetries: 1);
      expect(r.status, 200);
      expect(n, 2);
    });

    test('a spendsQuotaPerCall call keeps its own first-answer stop', () async {
      var n = 0;
      await expectLater(
        SupabaseService.retryColdStart(() async {
          n++;
          throw const FunctionException(status: 502, details: 'x');
        },
            functionName: 'validate-promo',
            backoffsMs: const [1, 1, 1],
            spendsQuotaPerCall: true,
            maxColdStartRetries: 1),
        throwsA(isA<FunctionException>()),
      );
      expect(n, 1);
      expect(events, contains('edge_function_no_retry_quota_call'));
    });
  });

  group('GatewayRetryPlan.forTap', () {
    test('engaged: an id from the minter, a cap of 1, the body entry', () {
      final p = GatewayRetryPlan.forTap(
          mint: () => 'req_0123456789abcdef0123', engaged: true);
      expect(p.requestId, 'req_0123456789abcdef0123');
      expect(p.maxColdStartRetries, 1);
      expect(p.bodyEntry, {'client_request_id': 'req_0123456789abcdef0123'});
    });

    test('switch set: no id, no cap, an empty body entry (the minter is not '
        'called)', () {
      var minted = 0;
      final p = GatewayRetryPlan.forTap(mint: () => 'x${minted++}', engaged: false);
      expect(p.requestId, isNull);
      expect(p.maxColdStartRetries, isNull);
      expect(p.bodyEntry, isEmpty);
      expect(minted, 0);
    });
  });

  group('requestReplayCodeOf', () {
    test('only a 409 with a known code', () {
      String? code(Object e) => requestReplayCodeOf(e);
      expect(
          code(const FunctionException(
              status: 409, details: {'error': 'x', 'code': 'in_progress'})),
          'in_progress');
      expect(
          code(const FunctionException(
              status: 409, details: {'error': 'x', 'code': 'refused'})),
          'refused');
      expect(
          code(const FunctionException(
              status: 409, details: {'error': 'x', 'code': 'other'})),
          isNull);
      expect(
          code(const FunctionException(
              status: 502, details: {'error': 'x', 'code': 'refused'})),
          isNull);
      expect(code(const FunctionException(status: 409, details: 'text')), isNull);
      expect(code(Exception('x')), isNull);
    });
  });
}
