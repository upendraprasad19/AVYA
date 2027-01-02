import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/typography.dart';

/// The frame of a dialog. A yes-or-no question is [wardConfirm]; everything
/// else opens this through [showWardDialog].
class WardDialog extends StatelessWidget {
  const WardDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.scrolls = false,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;

  /// For content that can outgrow a small screen or large text.
  final bool scrolls;

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: scrolls,
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: const BorderSide(color: AppColors.line2),
        ),
        title: title,
        content: content,
        actions: actions,
      );
}

Future<T?> showWardDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) =>
    showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );

/// Asks one question. True for [confirm], false for [cancel], null when it was
/// put away without an answer (a tap outside, the back key): the caller says
/// what null means, and it is often not "no".
Future<bool?> wardConfirm(
  BuildContext context, {
  Key? key,
  required String title,
  String? body,
  required String confirm,
  required String cancel,
  bool danger = false,
  bool barrierDismissible = true,
  Key? confirmKey,
  Key? cancelKey,
}) =>
    showWardDialog<bool>(
      context,
      barrierDismissible: barrierDismissible,
      builder: (dialog) {
        Widget answer(String label, bool value, Color color, Key? key) =>
            TextButton(
              key: key,
              onPressed: () => Navigator.of(dialog).pop(value),
              child: Text(
                label,
                style: AppTypography.mono
                    .copyWith(fontSize: 11, color: color, letterSpacing: 2),
              ),
            );
        return WardDialog(
          key: key,
          scrolls: true,
          title: Text(title, style: AppTypography.h3),
          content: body == null
              ? null
              : Text(
                  body,
                  style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
                ),
          actions: [
            answer(cancel, false, AppColors.textDim, cancelKey),
            answer(confirm, true, danger ? AppColors.bad : AppColors.accent,
                confirmKey),
          ],
        );
      },
    );
