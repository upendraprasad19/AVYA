// The box of Home's missed-workout question and its welcome-back card.

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

class HomeQuestionBox extends StatelessWidget {
  const HomeQuestionBox({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.closeKey,
    required this.onClose,
    required this.children,
  });

  final String eyebrow;
  final String title;
  final Key closeKey;
  final VoidCallback? onClose;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(
            AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    eyebrow,
                    style: AppTypography.mono
                        .copyWith(color: AppColors.accent, letterSpacing: 2),
                  ),
                ),
                Semantics(
                  label: 'Close',
                  button: true,
                  child: InkWell(
                    key: closeKey,
                    onTap: onClose,
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(Icons.close,
                          size: 18, color: AppColors.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
            Text(title, style: AppTypography.h3),
            ...children,
          ],
        ),
      );
}
