// Programme step 6c (plan `docs/plans/custom-food-ai-estimate.md`, E2): the call
// behind "Estimate with AI" in the custom food sheet.
//
// It is the SAME `ai-proxy` `type: 'food_text_analysis'` call the Log Food AI tab
// makes, so the server counts it as ONE AI text log (`trg_food_text_rate_limit`,
// 10 a day free) with no server change. It does NOT go through
// `AiBreakdownNotifier` (one global state, a text-keyed circuit breaker: both
// belong to that tab's card) and `spendsQuotaPerCall` is NOT passed, exactly like
// that call site: whether this type should pass it is OI-428 (founder decision
// pending), and this third call site follows whatever it decides.
//
// There is no circuit breaker: a one-tap user action, protected by the sheet's
// in-flight guards and the server's cap and refund.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, FunctionResponse;
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/gateway_retry_plan.dart';
import 'package:icanbefitter/core/utils/request_id.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'custom_food_estimate.dart';

enum EstimateFailure {
  rateLimited,
  auth,
  serviceError,
  unreadable,
  noEstimate,
  freeAiEnded
}

sealed class EstimateResult {
  const EstimateResult();
}

class EstimateOk extends EstimateResult {
  const EstimateOk(this.estimate);
  final CustomFoodEstimate estimate;
}

/// [message] is ALWAYS surface copy, never an exception's text (release errors,
/// CLAUDE.md 4.4 rule 17).
class EstimateFailed extends EstimateResult {
  const EstimateFailed(this.kind, this.message);
  final EstimateFailure kind;
  final String message;
}

/// How a thrown error is classified. Keyed on the HTTP status of a
/// `FunctionException`: 429 (the server's "Daily food analysis limit reached";
/// the token `food_text_daily_limit_reached` never reaches the client), 401 and
/// 403 are auth, 5xx and 0 (a network failure) are the service. The plain
/// `Exception('No active session ...')` `callFunction` throws is auth.
EstimateFailure classifyEstimateError(Object e) {
  if (e is FunctionException) {
    final status = e.status;
    final body = e.details.toString().toLowerCase();
    if (status == 429 || body.contains('daily food analysis limit')) {
      return EstimateFailure.rateLimited;
    }
    if (status == 401 || status == 403) return EstimateFailure.auth;
    return EstimateFailure.serviceError;
  }
  final text = e.toString().toLowerCase();
  if (text.contains('no active session') ||
      text.contains('session expired') ||
      text.contains('unauthorized') ||
      text.contains('jwt')) {
    return EstimateFailure.auth;
  }
  return EstimateFailure.serviceError;
}

String _copyFor(EstimateFailure kind) => switch (kind) {
      EstimateFailure.rateLimited => PurchaseCopy.foodAnalysisLimit(
          purchaseUi: showsUpgradeAffordance()),
      EstimateFailure.auth =>
        'Your session was refreshed. Tap ESTIMATE again.',
      EstimateFailure.serviceError =>
        'The AI is not available right now. Tap ESTIMATE again in a minute.',
      EstimateFailure.freeAiEnded => PurchaseCopy.freeAiEnded,
      EstimateFailure.unreadable =>
        'The AI answer was not readable. Tap ESTIMATE again.',
      EstimateFailure.noEstimate =>
        'The AI found no usable calories for this food. Type the values you know.',
    };

typedef FoodTextCaller = Future<FunctionResponse> Function(
    Map<String, dynamic> body);

class CustomFoodEstimator {
  CustomFoodEstimator({
    FoodTextCaller? caller,
    Future<void> Function()? verifyFromServer,
    Future<void> Function()? refreshSession,
    String Function()? requestIdMinter,
  })  : _call = caller ?? _defaultCaller,
        _mint = requestIdMinter ?? newRequestId,
        _verify = verifyFromServer,
        _refresh = refreshSession ?? _defaultRefresh;

  final FoodTextCaller _call;
  final String Function() _mint;
  final Future<void> Function()? _verify;
  final Future<void> Function() _refresh;

  static Future<FunctionResponse> _defaultCaller(Map<String, dynamic> body) =>
      SupabaseService.instance.callFunction(
        AppConstants.aiProxyFunction,
        body: body,
        // Same budget as AiBreakdownNotifier.analyse: ai-proxy answers 500 on a
        // transient Gemini timeout.
        retryOn500: true,
        // OI-428: the one-re-send cap. This seam carries the body only, so the
        // cap is read here and the id in estimate(): one switch, two reads, a
        // flip between them gives an id without the cap or the cap without an
        // id, both harmless.
        maxColdStartRetries: GatewayRetryFlags.capEngaged ? 1 : null,
      );

  static Future<void> _defaultRefresh() async {
    await SupabaseService.instance.client.auth.refreshSession();
  }

  /// One estimate for a serving of [amount]. Never throws.
  Future<EstimateResult> estimate(String text, {required double amount}) async {
    final stopwatch = Stopwatch()..start();
    final owner = HiveUserSession.currentOwnerFullId;
    try {
      try {
        // Cheap; resolves a stale free/PRO cache before the server's cap judges.
        await _verify?.call();
      } catch (_) {
        // Non-fatal: the server-side trigger is the authoritative gate.
      }
      unawaited(ErrorTelemetry.logEvent('food_ai_call_initiated',
          message: 'fn=custom_food_estimate text_len=${text.length}'));
      final retryPlan = GatewayRetryPlan.forTap(mint: _mint);
      final response = await _call({
        'type': 'food_text_analysis',
        'text': text,
        ...retryPlan.bodyEntry,
      });
      if (response.status != 200) {
        unawaited(ErrorTelemetry.logEvent('food_ai_call_failed',
            message:
                'fn=custom_food_estimate ms=${stopwatch.elapsedMilliseconds} status=${response.status}'));
        return EstimateFailed(
            EstimateFailure.serviceError, _copyFor(EstimateFailure.serviceError));
      }
      unawaited(ErrorTelemetry.logEvent('food_ai_call_succeeded',
          message:
              'fn=custom_food_estimate ms=${stopwatch.elapsedMilliseconds} status=${response.status}'));
      final data = response.data;
      if (data is! Map && data is! String) {
        return EstimateFailed(
            EstimateFailure.unreadable, _copyFor(EstimateFailure.unreadable));
      }
      final parsed = parseEstimate(data, amount: amount);
      if (parsed == null) {
        return EstimateFailed(
            EstimateFailure.noEstimate, _copyFor(EstimateFailure.noEstimate));
      }
      return EstimateOk(parsed);
    } catch (e, stack) {
      // OI-428: an expected answer of the replay design (HTTP 409): its own
      // copy, no bug row.
      final replayCode = requestReplayCodeOf(e);
      if (replayCode != null) {
        unawaited(ErrorTelemetry.logEvent('food_ai_call_failed',
            message:
                'fn=custom_food_estimate ms=${stopwatch.elapsedMilliseconds} status=409 code=$replayCode'));
        return EstimateFailed(
            EstimateFailure.serviceError, requestReplayCopy(replayCode));
      }
      if (noteFreeAiEnded(e, owner)) {
        return const EstimateFailed(
            EstimateFailure.freeAiEnded, PurchaseCopy.freeAiEnded);
      }
      final kind = classifyEstimateError(e);
      final status = e is FunctionException ? e.status : null;
      // Telemetry BEFORE the user-facing copy (Gate 15).
      unawaited(ErrorTelemetry.logEvent('food_ai_call_failed',
          message:
              'fn=custom_food_estimate ms=${stopwatch.elapsedMilliseconds} status=${status ?? 'n/a'} error_class=${e.runtimeType}'));
      unawaited(ErrorTelemetry.recordNonFatal(e, stack,
          reason: 'custom_food_estimate'));
      if (kind == EstimateFailure.auth) {
        try {
          await _refresh();
        } catch (_) {
          // The user can tap again; a failed refresh changes nothing else.
        }
      }
      return EstimateFailed(kind, _copyFor(kind));
    }
  }
}

/// Ticks the client's AI text-log counter for one SUCCEEDED call (the server
/// counted it itself). A provider so a widget test can record it: a Hive put
/// started in a widget test's fake zone wedges the session teardown.
typedef AiTextLogTick = Future<void> Function(bool isPro);

final aiTextLogTickProvider = Provider<AiTextLogTick>((ref) {
  return (bool isPro) => UsageCounterService.instance
      .increment(AppConstants.featureAiTextLogPro, isPro);
});

final customFoodEstimatorProvider = Provider<CustomFoodEstimator>((ref) {
  return CustomFoodEstimator(
    verifyFromServer: () async {
      await ref.read(subscriptionServiceProvider).verifyFromServer();
    },
  );
});
