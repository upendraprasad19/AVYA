import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../providers/free_ai_provider.dart';

/// True while this account may use the AI. An ended free account gets the PRO
/// sheet and false. Every door of the AI asks this first, before a camera, a
/// mic or a call; the server decides again on each call.
bool aiOpenOrOffer(BuildContext context, WidgetRef ref) {
  if (ref.read(freeAiStateProvider) != FreeAiState.ended) return true;
  offerAfterFreeAi(context);
  return false;
}

/// The PRO sheet of an ended account. It also asks the server for the date
/// again: when the stop is switched off, the next tap opens the AI.
void offerAfterFreeAi(BuildContext context) {
  unawaited(FreeAiWindow.instance.refresh());
  showPaywallSheet(context, feature: PurchaseCopy.freeAiEndedFeature);
}
