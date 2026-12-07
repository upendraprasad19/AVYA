// OI-649 (plan `docs/plan-reviews/oi649-load-error-timeout.md`): the ONE rule
// for how a provider whose load threw is asked again.
//
// Riverpod 3 asks again up to 10 times, `200 ms * 2^n` capped at 6.4 s (38 s in
// all), for ANY thrown `Exception`. A final answer (the admin dashboard's 403)
// therefore kept its screen on skeleton boxes for the whole ladder before the
// error state and its retry button showed (root CLAUDE.md §4.4 rule 13).
//
// This rule: a FINAL answer is never asked again; anything else at most twice
// (0.5 s, then 1 s). Wired as `ProviderScope(retry: appProviderRetry)` at the
// three entry points (`lib/main*.dart`). Kill switch
// `configBox['disable_provider_retry_rule']` (read silently, unreadable = rule
// ON, debug-set only): engaged, the library's own `defaultRetry` answers.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, FunctionException, PostgrestException;

import 'hive_service.dart';

/// An exception that is a final answer: asking again cannot change it.
abstract interface class FinalLoadAnswer {}

/// How many times a retryable failure is asked again.
const int kProviderMaxRetries = 2;

/// The first delay; each retry doubles it (0.5 s, 1 s).
const Duration kProviderRetryBaseDelay = Duration(milliseconds: 500);

// PGRST1xx request, PGRST2xx schema and PGRST3xx auth errors, a bare 4xx kept
// by the `fromJson` fallback (408 excluded: a timeout may pass), and the
// SQLSTATE classes 22 (data), 23 (integrity) and 42 (syntax / privilege).
final RegExp _finalPostgrestCode =
    RegExp(r'^(PGRST[123]\d\d|4(?!08)\d\d|22...|23...|42...)$');

/// True when [error] is a final answer, classified by TYPE (never by text).
bool isFinalLoadError(Object error) {
  if (error is Error ||
      error is ProviderException ||
      error is FinalLoadAnswer ||
      error is TimeoutException) {
    return true;
  }
  // A real HTTP answer: `callFunction` already owns the re-send of a gateway
  // 502/503/504 and spent its ladder, so a provider re-ask would multiply it.
  // Status 0 (`FunctionsFetchException`) is no answer at all: retryable.
  if (error is FunctionException) return error.status != 0;
  if (error is AuthException) {
    final status = int.tryParse(error.statusCode ?? '');
    return status != null && status >= 400 && status < 500 && status != 408;
  }
  if (error is PostgrestException) {
    final code = error.code;
    return code != null && _finalPostgrestCode.hasMatch(code);
  }
  return false;
}

/// True unless `configBox['disable_provider_retry_rule']` is `true`.
bool get providerRetryRuleEnabled {
  try {
    return HiveService.instance.configBox.get('disable_provider_retry_rule') !=
        true;
  } catch (_) {
    return true;
  }
}

/// The delay before the next ask, or null for none. `ProviderScope.retry`.
Duration? appProviderRetry(int retryCount, Object error) {
  if (!providerRetryRuleEnabled) {
    return ProviderContainer.defaultRetry(retryCount, error);
  }
  if (retryCount >= kProviderMaxRetries) return null;
  if (isFinalLoadError(error)) return null;
  return kProviderRetryBaseDelay * (1 << retryCount);
}
