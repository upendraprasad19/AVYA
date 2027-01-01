import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/services/finish_moments.dart';
import 'package:icanbefitter/features/train/widgets/rank_streak_row.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// Under the coach's line about a promotion: the next rank, how far it is (the
/// row the finish screen shows, when the streak is all that is missing), and one
/// question to ask. Nothing at the top rank, while the numbers are not in, or
/// once the user has risen further than [rank].
class PromotionNextStep extends ConsumerWidget {
  const PromotionNextStep({super.key, required this.rank, required this.onAsk});

  final String rank;
  final ValueChanged<String> onAsk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(nextRankViewProvider);
    if (view is! NextRankReady || view.inputsNotReady) {
      return const SizedBox.shrink();
    }
    int at(String code) => kRankLadder.indexWhere((e) => e.code == code);
    if (at(rank) < 0 || at(view.entry.code) != at(rank) + 1) {
      return const SizedBox.shrink();
    }
    final row = finishRankRow(view);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            WardroomCopy.nextRankEyebrow,
            style: AppTypography.monoXs
                .copyWith(color: AppColors.textMute, letterSpacing: 2),
          ),
          const SizedBox(height: 8),
          if (row != null)
            RankStreakRow(row)
          else
            Text(
              view.entry.displayName.toUpperCase(),
              style: AppTypography.mono
                  .copyWith(color: AppColors.accent, letterSpacing: 2),
            ),
          const SizedBox(height: 12),
          WardButton(
            label: WardroomCopy.nextRankAsk,
            onPressed: () => onAsk(WardroomCopy.nextRankAsk),
          ),
        ],
      ),
    );
  }
}
