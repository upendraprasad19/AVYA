// AS6e-1d (OI-300): the question before a free user's one review is spent.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../providers/progress_review_inputs_provider.dart';
import '../../providers/progress_review_provider.dart';
import '../../services/free_review_window.dart';
import '../../services/progress_review_sections.dart' show ReviewSectionId;
import '../../services/progress_review_view.dart';

/// The user's yes, or null.
Future<FreeReviewYes?> askForFreeReview(BuildContext context) =>
    showModalBottomSheet<FreeReviewYes>(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      builder: (_) => const _FreeReviewSheet(),
    );

/// It says what is true now, and a yes is to that. It goes when the question is
/// none any more: another account, a flag, PRO, too little left.
class _FreeReviewSheet extends ConsumerWidget {
  const _FreeReviewSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(progressReviewProvider);
    final inputs = ref.watch(progressReviewInputsProvider);
    final view = reviewViewOf(inputs, state);
    final owner = state.owner;
    if (owner == null || !view.canAsk || !view.asksFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = context.mounted ? ModalRoute.of(context) : null;
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
      return const SizedBox.shrink();
    }
    // The ONE place that makes a yes.
    final FreeReviewYes yes = (owner: owner, parts: readyPartsOf(view));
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
            Text(ProgressReviewCopy.freeLine(
                    view.ready.length, view.parts.length),
                style: AppTypography.body
                    .copyWith(color: AppColors.textDim, height: 1.4)),
            const SizedBox(height: 8),
            if (inputs is ReviewInputsRead)
              Text(
                  ProgressReviewCopy.freeSections(
                      {for (final l in inputs.sections) l.section}.length,
                      ReviewSectionId.values.length),
                  key: const Key('free_review_sections'),
                  style: AppTypography.body
                      .copyWith(color: AppColors.textDim, height: 1.4)),
            const SizedBox(height: 8),
            Text(ProgressReviewCopy.freeOpens(kReviewOpensDays),
                style: AppTypography.body
                    .copyWith(color: AppColors.textDim, height: 1.4)),
            const SizedBox(height: 16),
            for (final (key, label, variant, answer) in [
              ('yes', ProgressReviewCopy.freeYes, WardButtonVariant.primary, yes),
              ('no', ProgressReviewCopy.freeNo, WardButtonVariant.ghost, null),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: WardButton(
                    key: Key('free_review_$key'),
                    label: label,
                    variant: variant,
                    onPressed: () => Navigator.of(context).pop(answer),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
