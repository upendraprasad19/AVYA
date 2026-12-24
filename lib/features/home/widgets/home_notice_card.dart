// AS2c's notice box, taken out with AS6e-3b: one box for what Home says once.
// Plan docs/plans/athlete-state-as6e3b-review-news.md, D6.
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// A title and one line. A tap opens what it speaks of, the X puts it away. Not
/// a modal, no push. Its keys: [keyPrefix], `-open` and `-dismiss`.
class HomeNoticeCard extends StatelessWidget {
  const HomeNoticeCard({
    super.key,
    required this.keyPrefix,
    required this.title,
    required this.line,
    required this.onOpen,
    required this.onDismiss,
  });

  final String keyPrefix;
  final String title;
  final String line;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey(keyPrefix),
        margin: const EdgeInsets.fromLTRB(
            AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: '$title. $line',
                child: InkWell(
                  key: ValueKey('$keyPrefix-open'),
                  borderRadius: BorderRadius.circular(AppRadius.cardM),
                  onTap: onOpen,
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: AppTypography.mono.copyWith(
                                  color: AppColors.accent, letterSpacing: 2)),
                          const SizedBox(height: 4),
                          Text(line,
                              style: AppTypography.body
                                  .copyWith(color: AppColors.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              label: CaptainsLogCopy.newsDismiss,
              button: true,
              child: InkWell(
                key: ValueKey('$keyPrefix-dismiss'),
                onTap: onDismiss,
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
      );
}
