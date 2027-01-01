// The next rank and the streak towards it: on the finish screen and in the Sunday
// recap.

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../services/finish_moments.dart';

class RankStreakRow extends StatelessWidget {
  const RankStreakRow(this.rank, {super.key, this.line});

  final FinishRankRow rank;

  /// Said instead of the rank's own line.
  final String? line;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(rank.title.toUpperCase(),
                    style: AppTypography.mono
                        .copyWith(color: AppColors.accent, letterSpacing: 2)),
              ),
              Text('${rank.have} of ${rank.need}',
                  style:
                      AppTypography.mono.copyWith(color: AppColors.textDim)),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: rank.have / rank.need,
            minHeight: 4,
            color: AppColors.accent,
            backgroundColor: AppColors.line2,
          ),
          const SizedBox(height: 6),
          Text(
            line ?? rank.line,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: AppColors.textDim),
          ),
        ],
      );
}
