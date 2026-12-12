// lib/core/services/gateway_retry_plan.dart
//
// OI-428 (docs/plans/ai-gateway-retry-no-double-spend.md, 3.1 and 3.4): what ONE
// tap on a food, scan or cart AI call sends, decided once at the top of the tap.
//
// With the cap engaged (the default) the tap carries a fresh `client_request_id`
// in its body and `callFunction` is allowed ONE re-send of a gateway-shaped
// error. With the local switch set, the tap carries no id and no cap: the old
// four sends, byte for byte.
//
// `disable_gateway_retry_cap` follows the `SyncFlags` pattern (opt-out polarity,
// an unreadable box means engaged, debug-set only: a field rollback of the cap is
// a new build). Removal: its own OI.
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/request_id.dart';

class GatewayRetryFlags {
  const GatewayRetryFlags._();

  /// `configBox['disable_gateway_retry_cap'] = true` turns the cap and the id
  /// off. Read ONCE per tap, through [GatewayRetryPlan.forTap].
  static const String disableKey = 'disable_gateway_retry_cap';

  static bool get capEngaged {
    try {
      return HiveService.instance.configBox.get(disableKey) != true;
    } catch (_) {
      return true;
    }
  }
}

class GatewayRetryPlan {
  const GatewayRetryPlan._({
    required this.requestId,
    required this.maxColdStartRetries,
  });

  /// The id of this tap, or null with the switch set.
  final String? requestId;

  /// The re-send cap for `callFunction`: 1 with the cap engaged, null (today's
  /// three) with the switch set.
  final int? maxColdStartRetries;

  /// The body entry to spread into the request: `{client_request_id: <id>}` or
  /// nothing.
  Map<String, dynamic> get bodyEntry =>
      requestId == null ? const {} : {'client_request_id': requestId};

  /// Decide the plan for one tap. [mint] and [engaged] are test seams.
  factory GatewayRetryPlan.forTap({String Function()? mint, bool? engaged}) {
    final on = engaged ?? GatewayRetryFlags.capEngaged;
    if (!on)
      return const GatewayRetryPlan._(
        requestId: null,
        maxColdStartRetries: null,
      );
    return GatewayRetryPlan._(
      requestId: (mint ?? newRequestId)(),
      maxColdStartRetries: 1,
    );
  }
}

/// OI-428: the `code` of a server answer that says "this tap's request is
/// still running" (`in_progress`) or "no longer available" (`refused`): an HTTP
/// 409 whose body carries one of those two codes. Null for every other error.
/// These are expected answers of the replay design, not bugs: the screens show
/// their own copy and send no `client_errors` row.
String? requestReplayCodeOf(Object e) {
  if (e is! FunctionException || e.status != 409) return null;
  final details = e.details;
  if (details is! Map) return null;
  final code = details['code'];
  return (code == 'in_progress' || code == 'refused') ? code as String : null;
}

/// The user-facing words for a [requestReplayCodeOf] code.
String requestReplayCopy(String code) => code == 'in_progress'
    ? 'Still working on your last request. Wait a minute, then try again.'
    : 'That request is no longer available. Please try again.';
