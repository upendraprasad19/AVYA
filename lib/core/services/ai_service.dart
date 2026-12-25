import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_client_capabilities.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

/// Structured response from any AI Edge Function.
///
/// [reply] is the visible message text (ICBF_LOG tags already stripped
/// server-side). [actions] contains zero or more log actions to be routed
/// to the conversational log handler on the client.
///
/// [toolIntents] are typed write intents emitted by the server-side AI
/// coach tool registry (Phase A.6+). The dispatcher confirms each with the
/// user before executing it against the right Hive repository.
///
/// [toolCallsLog] is per-call telemetry from the server (tool name, status,
/// latency, etc.) — used for debugging the tool pipeline. Never surfaced
/// to end users.
class AiChatResponse {
  final String reply;
  final String modelUsed;
  final int tokensUsed;
  final List<Map<String, dynamic>> actions;
  final List<ToolIntent> toolIntents;
  final List<Map<String, dynamic>> toolCallsLog;

  /// APK +43 obs 2 — true when [reply] is the server's hardcoded
  /// "trouble reaching the model" apology (every bounded Gemini retry
  /// pass genuinely exhausted), not real model output. Callers persisting
  /// this turn to `coachBox` MUST mark it `failed: true` so
  /// [CoachInteractionRepository.recentHistoryExchanges] excludes it from
  /// the next request's replayed history — otherwise the model echoes the
  /// apology back as if it were a normal continuation once the outage has
  /// already cleared.
  final bool hadHardFailure;

  /// Part B — true only when the server's `refund_quota` actually gave this
  /// turn's daily unit back (a transport-class failure inside the 3/day refund
  /// budget). A hard failure that was NOT refunded (a content block, the budget
  /// spent, an older server that omits the field) still spent the unit, so the
  /// local daily tally must tick for it.
  final bool refunded;

  const AiChatResponse({
    required this.reply,
    required this.modelUsed,
    required this.tokensUsed,
    this.actions = const [],
    this.toolIntents = const [],
    this.toolCallsLog = const [],
    this.hadHardFailure = false,
    this.refunded = false,
  });
}

/// Calls Supabase Edge Functions for AI chat.
///
/// All AI calls go through Edge Functions — API keys are NEVER
/// exposed on the client.
///
/// Free users: Edge Function `ai-proxy` with 3-tier fallback
///   Cerebras Llama 3.1 8B -> Groq Llama 4 -> Gemini 2.0 Flash Lite
///
/// All users: single Edge Function `ai-proxy` (Gemini 3.1 Flash Lite)
///   Cerebras Llama 3.3 70B (direct)
class AiService {
  AiService._() {
    _registerLifecycle();
  }
  static final AiService _instance = AiService._();

  /// Tech-debt audit 2026-05-20 / A7 (B5 D9-D10) — prefer
  /// `ref.read(aiServiceProvider)` over `.instance`. The Provider
  /// exposes the same instance and wires
  /// `ref.listen(authUserIdTokenProvider, …)` so the cached Dio
  /// client is closed + dropped on user swap.
  @Deprecated(
      'Use ref.read(aiServiceProvider) — singleton path will be removed after full migration')
  static AiService get instance => _instance;

  final SupabaseService _supabase = SupabaseService.instance;
  Dio? _httpClient;

  /// Tech-debt audit 2026-05-20 / A7 — register cross-account reset
  /// hook so the cached [_httpClient] is closed + dropped when the
  /// user changes. The HTTP client itself is stateless across users
  /// (no auth bound to it — the bearer token is attached per-request),
  /// but closing it severs any in-flight inflight responses that may
  /// still resolve into the previous user's UI state.
  void _registerLifecycle() {
    SingletonLifecycleRegistry.register('AiService', _onUserChanged);
  }

  /// A7 — invoked from [SingletonLifecycleRegistry.notifyUserChanged].
  /// Closes + drops the cached HTTP client so the next call lazily
  /// rebuilds one. Delegates to the existing [dispose] method.
  void _onUserChanged() {
    dispose();
  }

  /// Lazily-created HTTP client for web fallback calls.
  /// Closed by [dispose] when the app shuts down.
  ///
  /// Tech-debt audit 2026-05-20 / D8: migrated to Dio. See SoT entry
  /// `dependency_canonical_http_client` (Dio is the canonical HTTP
  /// client for the app — lib-wide single dependency).
  Dio get _client => _httpClient ??= Dio();

  /// Closes the HTTP client. Call from app teardown (e.g. in main dispose).
  void dispose() {
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  /// Adapter: Dio's `response.data` may be auto-decoded (Map/List) or raw
  /// String depending on response Content-Type. Callsites that previously
  /// inspected `response.body` (always String pre-D8 migration) call
  /// through this helper to get the same shape.
  static String _bodyAsString(Response<dynamic> r) {
    final data = r.data;
    if (data == null) return '';
    if (data is String) return data;
    try {
      return json.encode(data);
    } catch (_) {
      return data.toString();
    }
  }

  // ── Error / size helpers ──────────────────────────────────────

  /// Pull a meaningful error message out of the Edge Function response body.
  ///
  /// Edge Functions return `{"error": "..."}` on non-200. Without this,
  /// callers would only see "status 400" and have no idea whether the user
  /// sent something too long, the snapshot blew past the 10KB limit, or
  /// the upstream model was actually down.
  static String? _extractError(dynamic data) {
    try {
      Map<String, dynamic>? map;
      if (data is String) {
        final decoded = json.decode(data);
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      } else if (data is Map) {
        map = Map<String, dynamic>.from(data);
      }
      if (map == null) return null;
      final err = map['error'];
      if (err is String && err.isNotEmpty) return err;
      final msg = map['message'];
      if (msg is String && msg.isNotEmpty) return msg;
    } catch (_) {
      // Fall through — unparseable body, nothing we can surface.
    }
    return null;
  }

  /// Server-side snapshot limit (ai-proxy, unified 2026-04-18).
  /// We stay a little under to absorb JSON overhead added by the platform.
  static const int _maxSnapshotBytes = 9500;

  /// The three separator characters `_shared/sanitize_for_prompt.ts`'s
  /// `sanitizeJsonForPrompt` re-escapes before the server measures the
  /// snapshot (Hermes 2026-09-26, L37-F2): each 1-char occurrence of one of
  /// these becomes the 6-char sequence `\uXXXX`, a net +5. `_compactContext`
  /// must budget against that SAME sanitised length, or a snapshot near this
  /// ceiling that happens to carry enough of these (a paste from certain
  /// word processors / PDF extractors) passes here and is then rejected
  /// server-side with "Snapshot too large" (B-pass finding, 2026-09-26).
  static const Set<int> _promptSeparatorCodeUnits = {0x2028, 0x2029, 0x0085};

  /// [encoded]'s length as the server measures it after
  /// `sanitizeJsonForPrompt` — see [_promptSeparatorCodeUnits].
  @visibleForTesting
  static int sanitizedLengthForTest(String encoded) =>
      _sanitizedLength(encoded);

  static int _sanitizedLength(String encoded) {
    var extra = 0;
    for (final unit in encoded.codeUnits) {
      if (_promptSeparatorCodeUnits.contains(unit)) extra += 5;
    }
    return encoded.length + extra;
  }

  /// Whether a chat turn can carry [snapshot] whole: [_compactContext] would
  /// drop nothing of it, and the server takes it.
  static bool snapshotFits(Map<String, dynamic> snapshot) =>
      _sanitizedLength(json.encode(snapshot)) <= _maxSnapshotBytes;

  /// Compact the context JSON so it fits inside the server's snapshot limit.
  ///
  /// Keeps the core profile / progress / today's data and trims the biggest
  /// optional fields first. Without this, any historical query that triggers
  /// `enrichContextForQuery` (exercise history, nutrition/weight trends) can
  /// easily blow past 10KB and get rejected with a generic 400.
  ///
  /// A9 — Spec §7.3 priority order (APK Test #4):
  ///   1. step_history_7d      ← pedometer history, cheapest to lose
  ///   2. water_7d             ← hydration trend, not needed per-turn
  ///   3. weight_trend         ← 90-day weight change + weigh-ins (a map)
  ///   4. nutrition_trend_7d   ← macro trend (keep meals_today — it's load-bearing)
  ///   5. exercise_history     ← past lift data
  ///   6. personal_records     ← PRs
  ///   7. coach_notices        ← in-app notices
  ///   8. truncate coaching_notes → 1000 chars
  ///   9. drop fitness_summary (last resort)
  ///
  /// Never-drop set (Captain Manual §2/§4/§8):
  ///   data_window_days, first_workout_date, workout_logs_count,
  ///   nutrition_logs_count_7d, sleep_logs_count_7d,
  ///   today_workout, yesterday_workout, week_lookahead,
  ///   meals_today, current_plan_summary,
  ///   current_rank, next_rank, eta_next_promotion,
  ///   subscription,
  ///   committed_at, committed_to_lt_cdr, days_since_commitment.
  Map<String, dynamic> _compactContext(Map<String, dynamic> context) {
    Map<String, dynamic> working = Map<String, dynamic>.from(context);
    int size() => _sanitizedLength(json.encode(working));
    if (size() <= _maxSnapshotBytes) return working;

    // Drop order — least load-bearing first.
    // NOTE: `current_rank` / `next_rank` / `subscription` / `committed_at`
    // and the anti-fab grounding keys are intentionally absent from this
    // list — they are identity-bearing and must survive all trim paths.
    // `meals_today` is also excluded: it is the only per-turn food log the
    // coach can reason about for protein-gap and calorie advice.
    const trimSteps = [
      'step_history_7d',   // 1 — pedometer history
      'water_7d',          // 2 — hydration trend series
      'weight_trend',      // 3 — 90-day weight change + weigh-ins
      'nutrition_trend_7d', // 4 — 7-day macro trend (meals_today kept)
      'nutrition_trend',   // 4b — legacy key (same domain, remove if present)
      'exercise_history',  // 5 — past lift data
      'personal_records',  // 6 — PRs
      'coach_notices',     // 7 — in-app notices
    ];
    for (final key in trimSteps) {
      if (size() <= _maxSnapshotBytes) return working;
      working.remove(key);
    }

    // Step 8: truncate coaching_notes to 1000 chars — it can grow unbounded
    // across sessions but the most recent 1000 chars carry ~90% of the signal.
    if (size() > _maxSnapshotBytes) {
      final notes = working['coaching_notes'];
      if (notes is String && notes.length > 1000) {
        working['coaching_notes'] = '${cutText(notes, 1000)}…';
      } else if (notes is Map) {
        // Drop everything except the most recent text field if present.
        final text = notes['text'] ?? notes['notes'];
        working['coaching_notes'] = text is String && text.length > 1000
            ? '${cutText(text, 1000)}…'
            : text;
      }
    }
    if (size() <= _maxSnapshotBytes) return working;

    // Step 9 (last resort): drop fitness_summary.
    working.remove('fitness_summary');
    return working;
  }

  /// Test-only seam exposing the private compaction routine.
  @visibleForTesting
  static Map<String, dynamic> compactForTest(Map<String, dynamic> ctx) {
    return AiService._instance._compactContext(ctx);
  }

  /// Test-only seam exposing the private response-building routine (APK +43
  /// obs 2 — pins `had_hard_failure` JSON → [AiChatResponse.hadHardFailure]).
  @visibleForTesting
  static AiChatResponse buildResponseForTest(Map<String, dynamic> data) {
    return AiService._instance._buildResponse(data);
  }

  // ── Response parsing helpers ──────────────────────────────────

  /// Parse the Edge Function response into an [AiChatResponse].
  AiChatResponse _parseResponse(dynamic data) {
    if (data is String) {
      try {
        final parsed = json.decode(data) as Map<String, dynamic>;
        return _buildResponse(parsed);
      } on FormatException catch (e) {
        throw AiServiceException('Malformed AI response JSON: $e');
      }
    }
    if (data is Map) {
      return _buildResponse(Map<String, dynamic>.from(data));
    }
    throw AiServiceException('Unexpected AI response format');
  }

  /// Pure / static parser for `tool_intents` field on an ai-proxy response.
  /// Defensive: a single malformed intent must not break the whole chat.
  /// Exposed as static so unit tests can assert multi-intent dispatch and
  /// snapshot-grounding contracts without spinning Hive/network/Riverpod.
  static List<ToolIntent> parseToolIntents(Map<String, dynamic> data) {
    final toolIntentsJson = (data['tool_intents'] as List?) ?? const [];
    final parsedIntents = <ToolIntent>[];
    for (final raw in toolIntentsJson) {
      if (raw is! Map) continue;
      try {
        parsedIntents
            .add(ToolIntent.fromJson(Map<String, dynamic>.from(raw)));
      } catch (e, st) {
        // audit-2026-05-11 H-42 — telemetry pair.
        debugPrint('[AiService] tool_intent parse failed: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'ai_service_parse_tool_intents'));
      }
    }
    return parsedIntents;
  }

  /// Build an [AiChatResponse] from a decoded JSON map.
  AiChatResponse _buildResponse(Map<String, dynamic> data) {
    final rawActions = data['actions'];

    // Phase A.6+ — typed write intents from the server tool registry.
    // ai-media-proxy does NOT emit tool_intents yet, so the field is
    // routinely absent there; default to empty list rather than null.
    final parsedIntents = parseToolIntents(data);

    // Per-call telemetry — tool name, status, latency, etc. Server-only
    // diagnostics; never surfaced to the user.
    final toolCallsLogJson = (data['tool_calls_log'] as List?) ?? const [];
    final parsedCallsLog = <Map<String, dynamic>>[];
    for (final raw in toolCallsLogJson) {
      if (raw is Map) {
        parsedCallsLog.add(Map<String, dynamic>.from(raw));
      }
    }

    return AiChatResponse(
      reply: data['reply'] as String? ?? data['response'] as String? ?? '',
      modelUsed: data['model_used'] as String? ?? 'unknown',
      tokensUsed: (data['tokens_used'] as num?)?.toInt() ?? 0,
      actions: (rawActions is List)
          ? rawActions
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
          : const [],
      toolIntents: parsedIntents,
      toolCallsLog: parsedCallsLog,
      hadHardFailure: data['had_hard_failure'] as bool? ?? false,
      refunded: data['refunded'] as bool? ?? false,
    );
  }

  // ── Free tier ─────────────────────────────────────────────────

  /// Send a message to the free-tier AI coach.
  ///
  /// The [context] map should contain the user's daily snapshot
  /// (~300 tokens) for personalised responses.
  ///
  /// Returns an [AiChatResponse] with reply text and any detected
  /// log actions, or throws on failure.
  ///
  /// [clientKey] (OI-503): the chat row's Hive key (`coach_<ms>`). The server
  /// stores it on its row so the restore writes that row back at the same key
  /// (one turn, one local row). Sent in BOTH transports.
  ///
  /// [clientRetry] (OI-505 fix 4): true ONLY when the user pressed Retry on this
  /// turn's own bubble. The server then returns the turn's stored answer when it
  /// already finished it, instead of running it again. A new ask, and every
  /// automatic re-send of a first send, leave it false. Sent in BOTH transports.
  ///
  /// [budget] (OI-505 fix 2): the caller's time limit; once it expires this call
  /// sends nothing more (see [CoachCallBudget]).
  Future<AiChatResponse> chat(
      String message, Map<String, dynamic> context,
      {List<Map<String, dynamic>>? history,
      String? clientKey,
      bool clientRetry = false,
      CoachCallBudget? budget}) async {
    final compact = _compactContext(context);
    try {
      final response = await _supabase.callFunction(
        'ai-proxy',
        body: {
          'message': message,
          'context': compact,
          'snapshot_json': compact,
          'client_capabilities': kCoachClientCapabilities,
          // Unit 2 — coach short-term memory (optional; omitted when empty/off).
          if (history != null && history.isNotEmpty) 'history': history,
          'client_key': ?clientKey,
          if (clientRetry) 'client_retry': true,
        },
        maxColdStartRetries: _coachResends,
        budget: budget,
      );

      if (response.status != 200) {
        final serverError = _extractError(response.data);
        throw AiServiceException(
          serverError ?? 'AI chat failed with status ${response.status}',
          statusCode: response.status,
        );
      }

      return _parseResponse(response.data);
    } on DioException catch (e) {
      // Tech-debt audit 2026-05-20 / D8: post-http→dio migration, network-
      // layer / CORS errors surface as DioException with connection/cancel/
      // unknown types. Treat as the old `http.ClientException` did — fall
      // back to direct HTTP path which has its own retry budget.
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.unknown) {
        return _directHttpCall('ai-proxy', message, compact,
            history: history,
            clientKey: clientKey,
            clientRetry: clientRetry,
            budget: budget);
      }
      rethrow;
    } catch (e) {
      // OI-505: an abandoned call's own stop is not a failure to report.
      if (e is TimeoutException) rethrow;
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(
          ErrorTelemetry.logEvent('ai_service_chat_failed', message: clipped));
      // Web fallback: 'Failed to fetch' is thrown by the browser fetch API
      if (errStr.contains('Failed to fetch')) {
        return _directHttpCall('ai-proxy', message, compact,
            history: history,
            clientKey: clientKey,
            clientRetry: clientRetry,
            budget: budget);
      }
      rethrow;
    }
  }

  /// Send a prediction request (onboarding, regenerate, PRO 30-day refresh).
  ///
  /// The Edge Function (`_shared/prediction_handler.ts`) owns the system
  /// prompt and a 3/day per-user quota, separate from the chat quota, and
  /// skips the `ai_coach_interactions` insert. Only the message is sent: the
  /// server ignores any caller-supplied prompt (single-owner audit
  /// 2026-09-26, P0 #5). A Gemini failure comes back as a 500, which
  /// `callFunction` deliberately does NOT retry — each retry would spend one
  /// of the day's 3 attempts.
  Future<AiChatResponse> predict(String message) async {
    try {
      final response = await _supabase.callFunction(
        'ai-proxy',
        body: {
          'message': message,
          'type': 'prediction',
        },
        maxColdStartRetries: _coachResends,
      );

      if (response.status != 200) {
        final serverError = _extractError(response.data);
        throw AiServiceException(
          serverError ?? 'Prediction failed with status ${response.status}',
          statusCode: response.status,
          code: _extractCode(response.data),
        );
      }

      return _parseResponse(response.data);
    } on FunctionException catch (e) {
      // `invoke` THROWS on every non-2xx, so the status check above never
      // sees a 429 or 500 — keep both here (B-pass c5d659f52986 Finding 1).
      throw predictionFailure(e);
    } catch (e) {
      if (e is AiServiceException) rethrow;
      throw AiServiceException('Prediction request failed: $e');
    }
  }

  /// A non-2xx from `ai-proxy`'s `prediction` type as an
  /// [AiServiceException] that keeps the HTTP status, the server's own
  /// `error` text and its `code`: 429 + `RATE_LIMITED` is the 3/day cap, 500
  /// a ledger or Gemini failure, 0 a request that never reached the server.
  /// `PredictionService.outcomeForError` reads the status and the code.
  @visibleForTesting
  static AiServiceException predictionFailure(FunctionException e) =>
      AiServiceException(
        _extractError(e.details) ?? 'Prediction failed with status ${e.status}',
        statusCode: e.status,
        code: _extractCode(e.details),
      );

  /// The body's `code` string, from the same shapes [_extractError] reads.
  static String? _extractCode(dynamic data) {
    try {
      final decoded = data is String ? json.decode(data) : data;
      if (decoded is Map) {
        final code = decoded['code'];
        if (code is String && code.isNotEmpty) return code;
      }
    } catch (_) {
      // Unparseable body — no code.
    }
    return null;
  }

  /// Direct HTTP fallback for web when Supabase client fails.
  /// Proactively refreshes JWT before making the call.
  ///
  /// Test #15.5 / Bug c01d57 — also retries 502/503/504 cold-start
  /// responses using the same schedule as `SupabaseService.retryColdStart`
  /// so the web/CORS fallback inherits cold-start resilience instead of
  /// surfacing the first 502 to the user.
  Future<AiChatResponse> _directHttpCall(
      String functionName, String message, Map<String, dynamic> context,
      {List<Map<String, dynamic>>? history,
      String? clientKey,
      bool clientRetry = false,
      CoachCallBudget? budget}) async {
    final url = '${AppConstants.supabaseUrl}/functions/v1/$functionName';
    // BUG-C (d3a1c7): fresh USER token or fail clearly — NEVER fall back to the
    // anon key for an authed Edge Function. ai-proxy validates the Bearer token
    // server-side and returns a confusing 401 "Invalid or expired token" for an
    // anon JWT, which read as "AI is down" (APK +34 obs 3). Hard-refresh if the
    // proactive refresh didn't yield a token; if the refresh token is itself
    // dead, surface a clear re-auth error instead of a silent anon 401.
    var token = await _supabase.ensureFreshToken() ??
        _supabase.client.auth.currentSession?.accessToken;
    if (token == null) {
      try {
        token =
            (await _supabase.client.auth.refreshSession()).session?.accessToken;
      } catch (_) {}
    }
    if (token == null || token.isEmpty) {
      throw AiServiceException('No active session. Please sign in again.',
          statusCode: 401);
    }
    // OI-505: the token work above can outlast the caller's time limit; the
    // first POST of this fallback is a send like any other.
    budget?.throwIfExpired();

    final compact = _compactContext(context);
    final response = await _retryHttpColdStart(
      () => _client.post<dynamic>(
        url,
        data: {
          'message': message,
          'context': compact,
          'snapshot_json': compact,
          'client_capabilities': kCoachClientCapabilities,
          // Unit 2 — coach short-term memory (optional; omitted when empty/off).
          if (history != null && history.isNotEmpty) 'history': history,
          'client_key': ?clientKey,
          if (clientRetry) 'client_retry': true,
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'apikey': AppConstants.supabaseAnonKey,
          },
          // Preserve the http-package shape: inspect statusCode after
          // success rather than throwing on non-2xx. Required for the
          // retry helper's 502/503/504 cold-start gate.
          validateStatus: (_) => true,
        ),
      ),
      functionName: functionName,
      budget: budget,
    );

    if (response.statusCode != 200) {
      String? serverError;
      try {
        final body = _bodyAsString(response);
        final decoded = json.decode(body);
        if (decoded is Map) serverError = _extractError(decoded);
      } catch (_) {}
      throw AiServiceException(
        serverError ?? 'Direct call failed: ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }

    final raw = response.data;
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : json.decode(_bodyAsString(response)) as Map<String, dynamic>;
    return _buildResponse(data);
  }

  /// Bounded retry mirror for the direct `Dio.post` fallback paths
  /// (`_directHttpCall` and `_directMediaHttpCall`). Mirrors the
  /// schedule + 502/503/504 gate + telemetry op_type from
  /// `SupabaseService.retryColdStart` but operates on `Response`
  /// status codes instead of `FunctionException`.
  ///
  /// Migrated to Dio 2026-05-21 (tech-debt audit 2026-05-20 / D8 — see
  /// SoT `dependency_canonical_http_client`). Uses `validateStatus: (_) => true`
  /// on every request so non-2xx responses surface as a Response (not a
  /// throw) — preserving the inspect-after-success shape.
  ///
  /// 4xx (incl. 401/403) and 500 are NOT retried — the response is
  /// returned to the caller which decides how to surface it.
  ///
  /// Test #15.5 / Bug c01d57 — closes-diagnose:
  /// 2026-05-15-ai-proxy-cold-start-budget-c01d57
  static const List<int> _httpColdStartBackoffsMs = [2000, 6000, 12000];

  /// audit-2026-05-16 / Obs 6 — Storage 404 retry budget.
  ///
  /// Test #16.1 / Bug 913261 mapped Storage 404 ("upload incomplete /
  /// CDN propagation race") to `HttpError(400, "storage", ...)`. 400s
  /// are not retried by `_retryHttpColdStart` (correct — most 400s are
  /// caller bugs). But Storage 404 specifically is an upload-CDN race
  /// that resolves in seconds — the new image just hasn't propagated.
  ///
  /// Smaller, faster schedule than cold-start (CDN propagation is
  /// typically sub-second). Up to ~5s total before giving up.
  /// closes-diagnose: 2026-05-16-photo-storage-retry
  static const List<int> _httpStorageRaceBackoffsMs = [500, 1500, 3000];

  Future<Response<dynamic>> _retryHttpColdStart(
    Future<Response<dynamic>> Function() invoke, {
    required String functionName,
    CoachCallBudget? budget,
  }) =>
      retryHttpColdStart(invoke,
          functionName: functionName,
          budget: budget,
          maxColdStartRetries: _coachResends);

  /// Scale phase 2a: a coach turn is sent again ONCE after a gateway error, 12 s
  /// later. The server knows a re-send only by its text, for 30 s. Null = the
  /// old three.
  static int? get _coachResends =>
      SyncFlags.gentleFunctionRetryEnabled ? 1 : null;

  /// The loop behind [_retryHttpColdStart], static so a test can drive it with
  /// an invoker and a sleep (OI-505: an abandoned coach call stops sending).
  @visibleForTesting
  static Future<Response<dynamic>> retryHttpColdStart(
    Future<Response<dynamic>> Function() invoke, {
    required String functionName,
    CoachCallBudget? budget,
    Future<void> Function(Duration)? sleep,
    int? maxColdStartRetries,
  }) async {
    // A capped call waits the LAST step, like `SupabaseService.retryColdStart`.
    final backoffs = maxColdStartRetries == null
        ? _httpColdStartBackoffsMs
        : List.filled(maxColdStartRetries, _httpColdStartBackoffsMs.last);
    final wait = sleep ?? (d) => Future<void>.delayed(d);
    int coldStartAttempt = 0;
    int storageRaceAttempt = 0;
    while (true) {
      // OI-505: first send, cold-start branch and storage-race branch all pass
      // through here; an abandoned call sends nothing more.
      budget?.throwIfExpired();
      final resp = await invoke();
      final isColdStart = resp.statusCode == 502 ||
          resp.statusCode == 503 ||
          resp.statusCode == 504;
      final isStorageRace = resp.statusCode == 400 &&
          _isStorageRaceBody(_bodyAsString(resp));

      if (isColdStart) {
        if (coldStartAttempt >= backoffs.length) return resp;
        final backoffMs = backoffs[coldStartAttempt];
        unawaited(ErrorTelemetry.logEvent(
          'edge_function_cold_start_retry',
          message:
              'fn=$functionName attempt=${coldStartAttempt + 1} status=${resp.statusCode} backoff_ms=$backoffMs path=direct_http',
        ));
        await wait(Duration(milliseconds: backoffMs));
        coldStartAttempt++;
        continue;
      }

      if (isStorageRace) {
        if (storageRaceAttempt >= _httpStorageRaceBackoffsMs.length) return resp;
        final backoffMs = _httpStorageRaceBackoffsMs[storageRaceAttempt];
        unawaited(ErrorTelemetry.logEvent(
          'edge_function_storage_race_retry',
          message:
              'fn=$functionName attempt=${storageRaceAttempt + 1} status=400 error_type=storage backoff_ms=$backoffMs',
        ));
        await wait(Duration(milliseconds: backoffMs));
        storageRaceAttempt++;
        continue;
      }

      return resp;
    }
  }

  /// Returns true if the response body is the typed storage-class error
  /// shape from ai-media-proxy v17: `{"error_type": "storage", ...}`.
  /// Tolerant of malformed/non-JSON bodies — anything that fails to
  /// parse or doesn't have `error_type == "storage"` returns false (no
  /// retry).
  static bool _isStorageRaceBody(String body) {
    if (body.isEmpty) return false;
    try {
      final m = json.decode(body);
      if (m is Map && m['error_type'] == 'storage') return true;
    } catch (_) {
      // Non-JSON body (e.g. plaintext "Bad Request"). No retry signal.
    }
    return false;
  }

  // ── PRO tier (retired 2026-04-18) ─────────────────────────────
  //
  // `chatPro` and `reason` used to route PRO traffic to the separate
  // `ai-proxy-pro` Edge Function (Cerebras Llama 3.3 70B) and the
  // reasoning backend (GLM-4.7 plan, never shipped). Both were merged
  // into the single Gemini-backed `ai-proxy` endpoint on 2026-04-18.
  // Callers should use `chat()` — server-side `isPro` gate handles
  // unlimited-vs-capped differentiation. `ai-proxy-pro` now returns
  // 410 Gone for any stragglers.

  // ── Media (PRO — Photo Analysis) ──────────────────────────────

  /// Send a message with an attached image to the PRO media AI coach.
  ///
  /// Requires active PRO subscription. The image at [mediaUrl] must
  /// already be uploaded to Supabase Storage. The Edge Function fetches
  /// it server-side and sends base64 to Gemini Flash for vision analysis.
  ///
  /// Returns an [AiChatResponse] with reply text and any detected
  /// log actions, or throws on failure.
  Future<AiChatResponse> chatWithMedia(
    String message,
    String mediaUrl,
    String mediaType,
    Map<String, dynamic> context, {
    // OI-503: the media row's Hive key, as in [chat]. Both transports.
    String? clientKey,
    // OI-505 fix 2: the caller's time limit. No retry marker: a photo turn has
    // no Retry button and always mints a new key.
    CoachCallBudget? budget,
  }) async {
    final compact = _compactContext(context);
    try {
      final response = await _supabase.callFunction(
        'ai-media-proxy',
        body: {
          'message': message,
          'media_url': mediaUrl,
          'media_type': mediaType,
          'context': compact,
          'snapshot_json': compact,
          'client_key': ?clientKey,
        },
        maxColdStartRetries: _coachResends,
        budget: budget,
      );

      if (response.status != 200) {
        final serverError = _extractError(response.data);
        throw AiServiceException(
          serverError ?? 'Media AI chat failed with status ${response.status}',
          statusCode: response.status,
        );
      }

      return _parseResponse(response.data);
    } on DioException catch (e) {
      // D8: network-layer failure → direct HTTP fallback (parity with chat()).
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.unknown) {
        return _directMediaHttpCall(message, mediaUrl, mediaType, compact,
            clientKey: clientKey, budget: budget);
      }
      rethrow;
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('ai_service_chat_with_media_failed',
          message: clipped));
      if (errStr.contains('Failed to fetch')) {
        return _directMediaHttpCall(message, mediaUrl, mediaType, compact,
            clientKey: clientKey, budget: budget);
      }
      rethrow;
    }
  }

  /// Direct HTTP fallback for media calls on web when Supabase client fails.
  /// Proactively refreshes JWT before making the call.
  ///
  /// Test #15.5 / Bug c01d57 — also retries 502/503/504 cold-start
  /// responses using `_retryHttpColdStart` so the ai-media-proxy
  /// web/CORS fallback inherits the same resilience as the primary
  /// `callFunction` path.
  Future<AiChatResponse> _directMediaHttpCall(
    String message,
    String mediaUrl,
    String mediaType,
    Map<String, dynamic> context, {
    String? clientKey,
    CoachCallBudget? budget,
  }) async {
    final url = '${AppConstants.supabaseUrl}/functions/v1/ai-media-proxy';
    // BUG-C (d3a1c7): fresh USER token or fail clearly — NEVER fall back to the
    // anon key for an authed Edge Function. ai-proxy validates the Bearer token
    // server-side and returns a confusing 401 "Invalid or expired token" for an
    // anon JWT, which read as "AI is down" (APK +34 obs 3). Hard-refresh if the
    // proactive refresh didn't yield a token; if the refresh token is itself
    // dead, surface a clear re-auth error instead of a silent anon 401.
    var token = await _supabase.ensureFreshToken() ??
        _supabase.client.auth.currentSession?.accessToken;
    if (token == null) {
      try {
        token =
            (await _supabase.client.auth.refreshSession()).session?.accessToken;
      } catch (_) {}
    }
    if (token == null || token.isEmpty) {
      throw AiServiceException('No active session. Please sign in again.',
          statusCode: 401);
    }
    // OI-505: as in `_directHttpCall`, the first POST is a send.
    budget?.throwIfExpired();

    final compact = _compactContext(context);
    final response = await _retryHttpColdStart(
      () => _client.post<dynamic>(
        url,
        data: {
          'message': message,
          'media_url': mediaUrl,
          'media_type': mediaType,
          'context': compact,
          'snapshot_json': compact,
          'client_key': ?clientKey,
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'apikey': AppConstants.supabaseAnonKey,
          },
          validateStatus: (_) => true,
        ),
      ),
      functionName: 'ai-media-proxy',
      budget: budget,
    );

    if (response.statusCode != 200) {
      String? serverError;
      try {
        final body = _bodyAsString(response);
        final decoded = json.decode(body);
        if (decoded is Map) serverError = _extractError(decoded);
      } catch (_) {}
      throw AiServiceException(
        serverError ?? 'Direct media call failed: ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }

    final raw = response.data;
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : json.decode(_bodyAsString(response)) as Map<String, dynamic>;
    return _buildResponse(data);
  }

}

/// Exception thrown by [AiService] when an Edge Function call fails.
class AiServiceException implements Exception {
  final String message;
  final int? statusCode;

  /// The response body's machine-readable `code` (e.g. `RATE_LIMITED`), when
  /// the server sent one. Distinguishes the prediction cap's own 429 from any
  /// other 429.
  final String? code;

  const AiServiceException(this.message, {this.statusCode, this.code});

  @override
  String toString() => 'AiServiceException: $message (status: $statusCode)';
}
