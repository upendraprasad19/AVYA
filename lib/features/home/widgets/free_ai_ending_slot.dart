import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../providers/free_ai_ending_provider.dart';
import 'home_notice_card.dart';

/// "Free AI ends on Sunday", from the Wednesday of week 4. A tap opens the PRO
/// sheet, the X puts it away.
class FreeAiEndingSlot extends ConsumerWidget {
  const FreeAiEndingSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = ref.watch(freeAiEndingProvider);
    if (card == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: HomeNoticeCard(
        keyPrefix: 'free-ai-ending',
        title: PurchaseCopy.freeAiEndsTitle,
        line: PurchaseCopy.freeAiEndsBody(card.meals),
        onOpen: () => showPaywallSheet(context,
            feature: PurchaseCopy.freeAiEndedFeature),
        onDismiss: () => ref.read(freeAiEndingProvider.notifier).close(),
      ),
    );
  }
}
