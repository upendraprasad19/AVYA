// AS6e-3a (OI-300): what the user can change now, under a review that stays.
// Plan docs/plans/athlete-state-as6e3-review-opens.md, D6. Mounted only behind
// `ProposalsFlag.enabled`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../../providers/card_rights_provider.dart';
import '../../providers/proposals_provider.dart';
import '../../services/free_review_window.dart';
import '../../services/proposal_catalogue.dart';
import '../../services/proposal_engine.dart' show kMaxOpenProposals;
import '../proposal_cards.dart';

class ReviewCards extends ConsumerWidget {
  const ReviewCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rights = ref.watch(cardRightsProvider);
    // Said only where a card stands that would not be here without the review.
    final opened = ref
        .watch(proposalsProvider)
        .any((p) => openedByReview(p.code, rights));
    final ends = reviewWindowEnds(ref.watch(freeReviewOnProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (opened && ends != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              ProgressReviewCopy.opened(CaptainsLogCopy.dayMonthYear(ends)),
              key: const Key('review_opened'),
              style: AppTypography.bodyM
                  .copyWith(color: AppColors.textDim, height: 1.4),
            ),
          ),
        const ProposalCards(limit: kMaxOpenProposals),
      ],
    );
  }
}
