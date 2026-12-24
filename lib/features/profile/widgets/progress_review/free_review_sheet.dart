// AS6e-1d (OI-300): the question before a free user's one review is spent.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../services/free_review_window.dart';
import '../../services/progress_review_view.dart';
import '../../services/proposals_flag.dart';

/// The user's yes, or null. The ONE place that makes a [FreeReviewYes].
Future<FreeReviewYes?> askForFreeReview(
  BuildContext context, {
  required String owner,
  required ReviewView view,
}) async {
  final ready = view.ready.length;
  final yes = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
    ),
    builder: (_) => _FreeReviewSheet(ready: ready, all: view.parts.length),
  );
  return yes == true ? (owner: owner, ready: ready) : null;
}

class _FreeReviewSheet extends ConsumerWidget {
  const _FreeReviewSheet({required this.ready, required this.all});

  final int ready, all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Another account: this question was not put to them.
    ref.listen(authUserIdTokenProvider, (_, _) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(ProgressReviewCopy.freeTitle,
                  style: AppTypography.titleM
                      .copyWith(color: AppColors.textPrimary)),
            ),
            const SizedBox(height: 8),
            Text(ProgressReviewCopy.freeLine(ready, all),
                style: AppTypography.body
                    .copyWith(color: AppColors.textDim, height: 1.4)),
            if (ProposalsFlag.enabled) ...[
              const SizedBox(height: 8),
              Text(ProgressReviewCopy.freeOpens(kReviewOpensDays),
                  style: AppTypography.body
                      .copyWith(color: AppColors.textDim, height: 1.4)),
            ],
            const SizedBox(height: 16),
            for (final (yes, label, variant) in const [
              (true, ProgressReviewCopy.freeYes, WardButtonVariant.primary),
              (false, ProgressReviewCopy.freeNo, WardButtonVariant.ghost),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: WardButton(
                    key: Key('free_review_${yes ? 'yes' : 'no'}'),
                    label: label,
                    variant: variant,
                    onPressed: () => Navigator.of(context).pop(yes),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
