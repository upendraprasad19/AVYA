// OI-649 (plan `docs/plan-reviews/oi649-load-error-timeout.md`): the time limit
// of ONE attempt of a `SupabaseService.callFunction` call.
//
// Before this file a call that the server never answered (a function that hung
// 111 s and 150 s, then died with 546) left its caller waiting for as long as
// the server did, and the screen behind it on its loading skeleton.
//
// The rule, in one place:
//   * an explicit `timeout` always wins;
//   * a call that carries a coach budget gets NO default (the budget owns its
//     limits: 75 s chat, 120 s photo, 90 s turn);
//   * any other call gets [kDefaultFunctionTimeout];
//   * the DEFAULT alone is switched off by `configBox['disable_function_default_timeout']`
//     (read silently, unreadable = ON, debug-set only, removal: its own OI).
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'coach_call_budget.dart';
import 'hive_service.dart';

/// OI-649: what the AI food text call shows when its own time limit ran out
/// (a `TimeoutException`, matched by TYPE never by text): say so, instead of
/// asking for a "clearer description".
const String kFoodAiTimeoutCopy = 'The AI took too long. Please try again.';

/// 120 s: the longest limit an existing no-budget caller already chose (the
/// weekly report's thinking-on call, `WeeklyReportCallGate.callTimeout`), and
/// under the 150 s at which a Supabase function is cut off.
const Duration kDefaultFunctionTimeout = Duration(seconds: 120);

/// Test seam: replaces [kDefaultFunctionTimeout] where the DEFAULT applies (an
/// explicit limit and a budget call are untouched). Null in production.
@visibleForTesting
Duration? debugDefaultFunctionTimeoutForTest;

/// True unless `configBox['disable_function_default_timeout']` is `true`. An
/// unreadable box (Hive not open, a closed box) is ON.
bool get functionDefaultTimeoutEnabled {
  try {
    return HiveService.instance.configBox.get('disable_function_default_timeout') !=
        true;
  } catch (_) {
    return true;
  }
}

/// The limit of one attempt, or null for none. See the library comment.
/// [defaultEnabled] is a test seam; null reads the switch.
Duration? effectiveFunctionTimeout(
  Duration? timeout,
  CoachCallBudget? budget, {
  bool? defaultEnabled,
}) {
  if (timeout != null) return timeout;
  if (budget != null) return null;
  if (!(defaultEnabled ?? functionDefaultTimeoutEnabled)) return null;
  return debugDefaultFunctionTimeoutForTest ?? kDefaultFunctionTimeout;
}
