import 'package:flutter/material.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// In place of the composer once the free weeks of AI are over. The thread
/// above it stays.
class CoachEndedBar extends StatelessWidget {
  const CoachEndedBar({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.line2))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(PurchaseCopy.freeAiEndedChat,
                style: AppTypography.body.copyWith(color: AppColors.textDim)),
            const SizedBox(height: 12),
            const FreeAiOfferButton(),
          ],
        ),
      );
}

/// Opens the PRO sheet; in a build that sells nothing it says so.
class FreeAiOfferButton extends StatelessWidget {
  const FreeAiOfferButton({super.key});

  @override
  Widget build(BuildContext context) => WardButton(
        label: showsUpgradeAffordance()
            ? PurchaseCopy.playBuyButton
            : PurchaseCopy.seeWhatProIncludes,
        onPressed: () => showPaywallSheet(context,
            feature: PurchaseCopy.freeAiEndedFeature),
      );
}
