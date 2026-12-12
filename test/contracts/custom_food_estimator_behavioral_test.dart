// test/contracts/custom_food_estimator_behavioral_test.dart
//
// Programme step 6c (plan docs/plans/custom-food-ai-estimate.md, E2): the call
// behind "Estimate with AI". A fake caller stands in for ai-proxy; the real
// `FunctionResponse` / `FunctionException` shapes are used.
//
// OI-428: the body is {type, text, client_request_id}, the id minted ONCE per tap
// by the injected `requestIdMinter`; a 409 `in_progress` / `refused` answer is an
// expected answer (its own copy, no bug row).
//
// Mutants (each reddens a test below): the body not exactly {type, text, id}; a
// non-200 read as OK; a FunctionException classified by the exception's text
// (the 429 body never carries food_text_daily_limit_reached); a plain 'No
// active session' Exception read as a service error; the message built from the
// exception text; no telemetry; the auth refresh skipped; a throw escaping.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/features/nutrition/services/custom_food_estimator.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, FunctionResponse;

Map<String, Object?> okReply() => {
      'meal_name': 'Coffee',
      'items': [
        {
          'name': 'Coffee',
          'quantity': '1 cup',
          'calories': 40,
          'protein': 2,
          'carbs': 5,
          'fat': 1,
          'fiber': 0,
        }
      ],
    };

void main() {
  late List<Map<String, dynamic>> bodies;
  late List<String> events;
  late List<String> nonFatal;
  late int refreshes;

  setUp(() {
    bodies = [];
    events = [];
    nonFatal = [];
    refreshes = 0;
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {String? message}) => events.add(op);
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, s, {required String reason, Map<String, String>? extra}) =>
            nonFatal.add(reason);
  });
  tearDown(() {
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
  });

  CustomFoodEstimator estimator(Future<FunctionResponse> Function() answer) =>
      CustomFoodEstimator(
        caller: (body) {
          bodies.add(body);
          return answer();
        },
        refreshSession: () async => refreshes++,
        requestIdMinter: () => 'req_0123456789abcdef0123',
      );

  test('success: exactly {type, text, id}, an EstimateOk, the three events', () async {
    final r = await estimator(
            () async => FunctionResponse(status: 200, data: okReply()))
        .estimate('Coffee (1 cup, 250 ml)', amount: 250);
    expect(r, isA<EstimateOk>());
    expect((r as EstimateOk).estimate.calories, 40);
    expect(bodies.single, {
      'type': 'food_text_analysis',
      'text': 'Coffee (1 cup, 250 ml)',
      'client_request_id': 'req_0123456789abcdef0123',
    });
    expect(events, ['food_ai_call_initiated', 'food_ai_call_succeeded']);
    expect(nonFatal, isEmpty);
  });

  test('a JSON String body parses too', () async {
    final r = await estimator(() async => FunctionResponse(
            status: 200,
            data:
                '{"items":[{"calories":50,"protein":1,"carbs":10,"fat":0,"fiber":1}]}'))
        .estimate('x (1 serving, 100 g)', amount: 100);
    expect(r, isA<EstimateOk>());
  });

  test('a 200 with nothing usable is noEstimate; a non-200 and a list body are '
      'not OK', () async {
    var r = await estimator(() async =>
            FunctionResponse(status: 200, data: {'items': <Object>[]}))
        .estimate('x', amount: 100);
    expect((r as EstimateFailed).kind, EstimateFailure.noEstimate);
    expect(r.message, contains('no usable calories'));

    r = await estimator(() async => FunctionResponse(status: 200, data: [1]))
        .estimate('x', amount: 100);
    expect((r as EstimateFailed).kind, EstimateFailure.unreadable);

    r = await estimator(() async => FunctionResponse(status: 503, data: null))
        .estimate('x', amount: 100);
    expect((r as EstimateFailed).kind, EstimateFailure.serviceError);
  });

  group('thrown errors are classified by status and never leak their text', () {
    Future<EstimateFailed> thrown(Object e) async {
      final r = await estimator(() async => throw e).estimate('x', amount: 100);
      return r as EstimateFailed;
    }

    test('429 (the server body says Daily food analysis limit reached)',
        () async {
      final r = await thrown(FunctionException(
          status: 429,
          details: {
            'error': 'Daily food analysis limit reached (10/day). Try again tomorrow.'
          }));
      expect(r.kind, EstimateFailure.rateLimited);
      expect(r.message, contains('Daily food analysis limit reached'));
    });

    test('a 400-class status whose body names the limit is still the limit',
        () async {
      final r = await thrown(FunctionException(
          status: 400, details: 'Daily food analysis limit reached'));
      expect(r.kind, EstimateFailure.rateLimited);
    });

    test('401 and 403 are auth and refresh the session once', () async {
      var r = await thrown(FunctionException(status: 401, details: 'jwt'));
      expect(r.kind, EstimateFailure.auth);
      expect(refreshes, 1);
      r = await thrown(FunctionException(status: 403, details: 'no'));
      expect(r.kind, EstimateFailure.auth);
      expect(refreshes, 2);
    });

    test('the plain "No active session" Exception is auth, not a service error',
        () async {
      final r = await thrown(Exception('No active session. Please sign in again.'));
      expect(r.kind, EstimateFailure.auth);
      expect(refreshes, 1);
    });

    test('500, 502, 503, 504 and status 0 (network) are the service', () async {
      for (final s in [500, 502, 503, 504, 0]) {
        final r = await thrown(FunctionException(status: s, details: 'x'));
        expect(r.kind, EstimateFailure.serviceError, reason: '$s');
      }
      expect(refreshes, 0);
    });

    test('anything else is the service, and the message is surface copy only',
        () async {
      final r = await thrown(StateError('secret internal detail 4242'));
      expect(r.kind, EstimateFailure.serviceError);
      expect(r.message, isNot(contains('4242')));
      expect(r.message, isNot(contains('StateError')));
    });

    test('telemetry: the failed event and one non-fatal reason, before the copy',
        () async {
      await thrown(FunctionException(status: 502, details: 'x'));
      expect(events, ['food_ai_call_initiated', 'food_ai_call_failed']);
      expect(nonFatal, ['custom_food_estimate']);
    });
  });

  test('the verify step failing does not stop the call', () async {
    final e = CustomFoodEstimator(
      caller: (body) async => FunctionResponse(status: 200, data: okReply()),
      verifyFromServer: () async => throw StateError('verify down'),
    );
    expect(await e.estimate('x', amount: 250), isA<EstimateOk>());
  });

  test('classifyEstimateError on its own', () {
    expect(classifyEstimateError(FunctionException(status: 429)),
        EstimateFailure.rateLimited);
    expect(classifyEstimateError(Exception('JWT expired')),
        EstimateFailure.auth);
    expect(classifyEstimateError(Exception('socket')),
        EstimateFailure.serviceError);
  });

  test('OI-428: a 409 in_progress / refused answer has its own copy and no bug row',
      () async {
    for (final code in ['in_progress', 'refused']) {
      nonFatal.clear();
      final r = await estimator(() async => throw FunctionException(
            status: 409,
            details: {'error': 'x', 'code': code},
          )).estimate('x (1 serving, 100 g)', amount: 100);
      expect(r, isA<EstimateFailed>());
      expect((r as EstimateFailed).message,
          code == 'in_progress' ? contains('Still working') : contains('no longer available'));
      expect(nonFatal, isEmpty, reason: 'an expected answer is not a bug row');
    }
    // A 409 with no known code is an ordinary service error and IS logged.
    nonFatal.clear();
    final other = await estimator(() async => throw FunctionException(
          status: 409,
          details: {'error': 'x', 'code': 'something_else'},
        )).estimate('x (1 serving, 100 g)', amount: 100);
    expect((other as EstimateFailed).kind, EstimateFailure.serviceError);
    expect(nonFatal, isNotEmpty);
  });
}
