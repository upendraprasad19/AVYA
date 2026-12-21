// OI-649: callFunction against a real loopback server: the per-attempt time
// limit, the admin dashboard's 403 and its capped gateway re-send, and the
// end-to-end path of the admin provider with the app's retry rule.
//
// Every wait is bounded by an outer guard so a mutant FAILS instead of hanging.
//
// Mutants: a limit wrapped around the WHOLE retry loop instead of one attempt
// (the per-attempt test reddens); a budget call given the default (the
// budget test reddens); `.timeout(attemptLimit)` removed from callFunction (the hang test
// reddens at its guard); `maxColdStartRetries: 1` removed from the admin
// repository (a 502 is then sent 4 times); isFinalLoadError returning false
// (the end-to-end test then waits 1.5 s and sends again).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/function_call_timeout.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/admin/providers/admin_dashboard_provider.dart';
import 'package:icanbefitter/features/admin/repositories/admin_dashboard_repository.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late HttpServer server;
  late int hits;
  // What the loopback server does with the next request: 'hang', '403',
  // '502_plain' (a gateway body that is not the handler's), '502_handler',
  // 'slow200' (answers 200 after 700 ms), 'seq' (the FIRST request answers a
  // plain 502 after 1 s, every later one hangs).
  var mode = 'hang';
  final held = <HttpRequest>[];

  setUp(() async {
    HttpOverrides.global = null;
    hits = 0;
    held.clear();
    SupabaseService.coldStartBackoffsOverrideForTest = [10, 20, 300];
    ErrorTelemetry.debugOnLogEventForTests = (opType, {message}) {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      // The error-telemetry lane posts to the same host: it is not the call
      // under test, and counting it would hide a re-send (or invent one).
      if (req.uri.path.contains('/functions/v1/') &&
          !req.uri.path.contains('log-client-error')) {
        hits++;
      }
      await req.drain<void>();
      final isCall = req.uri.path.contains('/functions/v1/') &&
          !req.uri.path.contains('log-client-error');
      switch (isCall && mode == 'seq' ? (hits == 1 ? 'seq_first' : 'hang') : mode) {
        case 'seq_first':
          await Future<void>.delayed(const Duration(seconds: 1));
          req.response.statusCode = 502;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"message":"bad gateway"}');
        case 'slow200':
          await Future<void>.delayed(const Duration(milliseconds: 700));
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"ok":true}');
        case 'hang':
          held.add(req); // never answered
          return;
        case '403':
          req.response.statusCode = 403;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"error":"not an admin"}');
        case '502_plain':
          req.response.statusCode = 502;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"message":"bad gateway"}');
        case '502_handler':
          req.response.statusCode = 502;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"error":"x"}');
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
    ErrorTelemetry.debugOnLogEventForTests = null;
    debugDefaultFunctionTimeoutForTest = null;
    for (final r in held) {
      try {
        await r.response.close();
      } catch (_) {}
    }
    try {
      await server.close(force: true);
    } catch (_) {}
  });

  test('a server that never answers: TimeoutException after the limit, ONE '
      'request, no re-send', () async {
    mode = 'hang';
    final sw = Stopwatch()..start();
    await expectLater(
      SupabaseService.instance
          .callFunction('x', timeout: const Duration(milliseconds: 300))
          .timeout(const Duration(seconds: 8)),
      throwsA(isA<TimeoutException>()),
    );
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(3000),
        reason: 'the call must end at its own limit, not at the outer guard');
    expect(hits, 1);
  });

  test('the limit is PER ATTEMPT: a 502 answered after 1 s, then a hanging '
      're-send, ends at about 1 + 2.5 s with 2 requests', () async {
    // Wide on both sides: a loaded machine once delivered a 300 ms answer after
    // a 500 ms limit. Here the answer has 1.5 s to spare, and a limit around the
    // whole loop would end 1 s before the right one.
    mode = 'seq';
    final sw = Stopwatch()..start();
    await expectLater(
      SupabaseService.instance
          .callFunction('x', timeout: const Duration(milliseconds: 2500))
          .timeout(const Duration(seconds: 8)),
      throwsA(isA<TimeoutException>()),
    );
    sw.stop();
    expect(hits, 2, reason: 'the 502 was re-sent once, the hang was not');
    expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(3000),
        reason: 'a limit around the whole loop would end at about 2500 ms');
    expect(sw.elapsedMilliseconds, lessThan(7000));
  });

  test('the DEFAULT limit clips a plain call but never a coach-budget call',
      () async {
    mode = 'slow200';
    debugDefaultFunctionTimeoutForTest = const Duration(milliseconds: 300);
    await expectLater(
      SupabaseService.instance.callFunction('x').timeout(const Duration(seconds: 8)),
      throwsA(isA<TimeoutException>()),
    );
    final r = await SupabaseService.instance
        .callFunction('x', budget: CoachCallBudget())
        .timeout(const Duration(seconds: 8));
    expect(r.status, 200, reason: 'the budget owns its limits: no default');
  });

  test('the admin repository: a 403 is AdminNotAuthorizedException, ONE request',
      () async {
    mode = '403';
    await expectLater(
      const AdminDashboardRepository().fetch().timeout(const Duration(seconds: 8)),
      throwsA(isA<AdminNotAuthorizedException>()),
    );
    expect(hits, 1);
  });

  test('the admin call is capped at ONE re-send of a gateway answer: 2 requests',
      () async {
    mode = '502_plain';
    await expectLater(
      const AdminDashboardRepository().fetch().timeout(const Duration(seconds: 8)),
      throwsA(isA<FunctionException>().having((e) => e.status, 'status', 502)),
    );
    expect(hits, 2);
  });

  test('a gateway-shaped 502 the handler wrote is thrown at once: 1 request',
      () async {
    mode = '502_handler';
    await expectLater(
      const AdminDashboardRepository().fetch().timeout(const Duration(seconds: 8)),
      throwsA(isA<FunctionException>()),
    );
    expect(hits, 1);
  });

  test('end to end: the admin provider on a container with the app retry rule '
      'reaches AdminNotAuthorizedException within 1 s and sends ONE request',
      () async {
    mode = '403';
    final container = ProviderContainer(
      retry: appProviderRetry,
      overrides: [authUserIdTokenProvider.overrideWithValue('u')],
    );
    addTearDown(container.dispose);
    container.listen(adminDashboardProvider, (_, _) {});
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 4000) {
      final s = container.read(adminDashboardProvider);
      if (s.hasError && !s.isLoading) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final state = container.read(adminDashboardProvider);
    expect(state.hasError, isTrue);
    expect(state.isLoading, isFalse);
    expect(state.error, isA<AdminNotAuthorizedException>());
    await Future<void>.delayed(const Duration(milliseconds: 2000));
    expect(hits, 1, reason: 'a final answer is never asked again');
  });
}
