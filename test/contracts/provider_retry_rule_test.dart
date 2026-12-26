// OI-649: the ONE rule for how a provider whose load threw is asked again
// (lib/core/services/provider_retry.dart). Pure: a table over the error types.
//
// Mutants (each reddens a test below): isFinalLoadError returns false for
// everything; the retry cap raised; the FunctionException status-0 case made
// final; a PostgREST SQLSTATE class dropped from the pattern.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';
import 'package:icanbefitter/features/admin/repositories/admin_dashboard_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const finalErrors = <String, Object>{
    'AdminNotAuthorizedException': AdminNotAuthorizedException(),
    'TimeoutException': _Timeout(),
    'StateError (an Error)': _AnError(),
  };

  for (final e in finalErrors.entries) {
    test('${e.key} is final: never asked again', () {
      expect(isFinalLoadError(_unwrap(e.value)), isTrue);
      expect(appProviderRetry(0, _unwrap(e.value)), isNull);
    });
  }

  for (final status in [400, 401, 403, 404, 408, 429, 500, 502, 503, 504]) {
    test('FunctionException $status is a real answer: final', () {
      final err = FunctionException(status: status);
      expect(isFinalLoadError(err), isTrue);
      expect(appProviderRetry(0, err), isNull);
    });
  }

  test('FunctionException status 0 (no answer at all) is retried twice', () {
    final err = FunctionException(status: 0);
    expect(appProviderRetry(0, err), const Duration(milliseconds: 500));
    expect(appProviderRetry(1, err), const Duration(seconds: 1));
    expect(appProviderRetry(2, err), isNull);
  });

  test('AuthException: a 4xx string is final, 5xx / unparseable / null retry',
      () {
    expect(isFinalLoadError(const AuthException('x', statusCode: '401')), isTrue);
    expect(isFinalLoadError(const AuthException('x', statusCode: '429')), isTrue);
    expect(isFinalLoadError(const AuthException('x', statusCode: '408')), isFalse);
    expect(isFinalLoadError(const AuthException('x', statusCode: '503')), isFalse);
    expect(isFinalLoadError(const AuthException('x', statusCode: 'abc')), isFalse);
    expect(isFinalLoadError(const AuthException('x')), isFalse);
  });

  test('PostgrestException: request, schema, auth, data, integrity, privilege '
      'codes are final; an outage code and a null code retry', () {
    for (final code in [
      'PGRST116', 'PGRST200', 'PGRST301', '42501', '23505', '22P02', '400', '404'
    ]) {
      expect(isFinalLoadError(PostgrestException(message: 'm', code: code)),
          isTrue,
          reason: code);
    }
    for (final code in ['PGRST002', '08006', '57014', '40001', '408', 'null']) {
      expect(isFinalLoadError(PostgrestException(message: 'm', code: code)),
          isFalse,
          reason: code);
    }
    expect(isFinalLoadError(PostgrestException(message: 'm')), isFalse);
  });

  test('a socket failure and an unknown Exception are retried twice, no more',
      () {
    for (final err in <Object>[
      const SocketException('down'),
      Exception('boom'),
    ]) {
      expect(appProviderRetry(0, err), const Duration(milliseconds: 500));
      expect(appProviderRetry(1, err), const Duration(seconds: 1));
      expect(appProviderRetry(2, err), isNull);
    }
  });

  test('the library default is what this rule replaced: 10 asks over ~38 s',
      () {
    var total = Duration.zero;
    var n = 0;
    while (true) {
      final d = ProviderContainer.defaultRetry(n, Exception('x'));
      if (d == null) break;
      total += d;
      n++;
    }
    expect(n, 10);
    expect(total, const Duration(milliseconds: 38200));
  });
}

Object _unwrap(Object v) => v is _Timeout
    ? TimeoutException('t')
    : v is _AnError
        ? StateError('s')
        : v;

class _Timeout {
  const _Timeout();
}

class _AnError {
  const _AnError();
}
