import 'package:flutter/material.dart';

import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_dialog.dart';

/// What the user wants after the renewal could not be stopped.
enum BillingChoice { openStore, tryAgain, deleteAnyway }

/// Asks it. Null: put away, and the account stays. [hasPlay]: their PRO is from
/// Google Play; where that was not what failed, its renewal is off by now.
Future<BillingChoice?> askBillingChoice(BuildContext context,
    {required bool play, bool hasPlay = false}) {
  return showWardDialog<BillingChoice>(
    context,
    builder: (dialog) {
      Widget answer(String label, BillingChoice value, Color color) =>
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(value),
            child: Text(
              label,
              style: AppTypography.mono
                  .copyWith(fontSize: 11, color: color, letterSpacing: 2),
            ),
          );
      return WardDialog(
        key: const ValueKey('billing-not-stopped'),
        scrolls: true,
        title: Text(PurchaseCopy.billingNotStoppedTitle,
            style: AppTypography.h3),
        content: Text(
          play
              ? PurchaseCopy.billingNotStoppedPlay
              : [
                  PurchaseCopy.billingNotStoppedWeb,
                  if (hasPlay) PurchaseCopy.billingPlayMayBeStopped,
                ].join('\n\n'),
          style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
        ),
        actions: [
          if (play)
            answer(PurchaseCopy.playManageButton, BillingChoice.openStore,
                AppColors.accent),
          answer(PurchaseCopy.billingTryAgain, BillingChoice.tryAgain,
              AppColors.accent),
          answer(PurchaseCopy.billingDeleteAnyway, BillingChoice.deleteAnyway,
              AppColors.bad),
        ],
      );
    },
  );
}
