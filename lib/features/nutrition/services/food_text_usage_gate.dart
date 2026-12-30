import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'package:icanbefitter/features/ai_coach/services/free_ai_gate.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

/// True when the daily AI text-log limit leaves room for one more call (the one
/// rule of the Log Food AI tab, its mic and, since programme step 6c, the custom
/// food sheet's "Estimate with AI"). At the cap a free user sees the paywall and
/// a PRO user gets [onMessage]; the caller stops. An ended free account is
/// asked for first: under the cap it would pass. The server's
/// `trg_food_text_rate_limit` is the authority; this only spares a doomed call.
///
/// `context.mounted` is checked where the original widget method checked
/// `mounted`: after the cap test, before the awaited gate.
Future<bool> passesFoodTextUsageGate(
  BuildContext context,
  WidgetRef ref, {
  required bool isPro,
  required void Function(String message) onMessage,
}) async {
  if (!aiOpenOrOffer(context, ref)) return false;
  final usage = UsageCounterService.instance;
  if (usage.canUse(AppConstants.featureAiTextLogPro, isPro)) return true;
  if (!context.mounted) return false;
  // Free user exhausted daily limit -> show paywall
  await SubscriptionService.instance.gateAndVerify(
    AppConstants.featureAiTextLogPro,
    onPro: () {
      // PRO user exhausted daily limit -> inform them
      onMessage('Daily AI text log limit reached. Try again tomorrow.');
    },
    onFree: () {
      if (!context.mounted) return;
      showPaywallSheet(context, feature: 'AI Food Analysis');
    },
  );
  return false;
}
