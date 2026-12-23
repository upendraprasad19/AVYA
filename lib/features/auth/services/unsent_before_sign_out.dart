import 'dart:async';

import 'package:flutter/material.dart';

import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_button.dart';

/// Before a sign-out the user asked for: a sign-out empties the phone, so what the
/// cloud does not have yet is sent first (10 s at most). Did that fail, the user
/// decides (founder, 2026-12-23). True: go on with the sign-out.
///
/// Nothing unsent: returns at once and shows nothing.
Future<bool> confirmUnsentBeforeSignOut(BuildContext context,
    {SyncService? sync}) async {
  final service = sync ?? SyncService.instance;
  // A second tap while the first sign-out runs: it was asked already, and
  // "stay" could not stop it.
  if (AuthNotifier.signOutInProgress) return true;
  if (!service.hasUnsentPushes) return true;

  final navigator = Navigator.of(context, rootNavigator: true);
  final saving = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: _Frame(
        content: Row(children: [
          const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppColors.accent)),
          const SizedBox(width: 14),
          Expanded(
              child: Semantics(
                  liveRegion: true,
                  child: const _Words(SignOutCopy.savingFirst))),
        ]),
      ),
    ),
  );
  unawaited(navigator.push(saving));
  var sent = false;
  try {
    sent = await service.flushForSignOut();
  } finally {
    if (saving.isActive) navigator.removeRoute(saving);
  }
  if (sent) return true;
  if (!context.mounted) {
    service.stayedSignedIn();
    return false;
  }

  final leave = await showDialog<bool>(
    context: context,
    builder: (ctx) => _Frame(
      content: const _Words(SignOutCopy.unsentQuestion),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(
            SignOutCopy.stay,
            style: AppTypography.monoXs.copyWith(
              color: AppColors.accent,
              letterSpacing: 2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        WardButton(
          label: SignOutCopy.leaveAnyway,
          variant: WardButtonVariant.danger,
          fullWidth: false,
          size: WardButtonSize.small,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  if (leave == true) return true;
  service.stayedSignedIn();
  return false;
}

class _Frame extends StatelessWidget {
  const _Frame({required this.content, this.actions});
  final Widget content;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: const BorderSide(color: AppColors.line2),
        ),
        content: content,
        actions: actions,
      );
}

class _Words extends StatelessWidget {
  const _Words(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: AppTypography.body.copyWith(color: AppColors.textDim));
}
