import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../services/captains_log.dart';
import '../../services/captains_log_text.dart';

/// One entry of the Captain's Log: title, what the logs say, one detail line
/// and how much data stands behind it. One semantics node wherever it is drawn.
class CaptainsLogEntryCard extends StatelessWidget {
  const CaptainsLogEntryCard({super.key, required this.entry});

  final CaptainsLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final text = captainsLogTextOf(entry);
    final known = entry.state == CaptainsLogState.known;
    final detail = text.detail;
    final chip = text.chip;
    return MergeSemantics(
      child: WardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text.title,
              style: AppTypography.mono.copyWith(
                color: AppColors.accent,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 8),
            for (final line in text.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  line,
                  style: known
                      ? AppTypography.titleS.copyWith(
                          color: AppColors.textPrimary,
                          height: 1.4,
                        )
                      : AppTypography.bodyM.copyWith(
                          color: AppColors.textDim,
                          height: 1.4,
                        ),
                ),
              ),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(
                detail,
                style: AppTypography.bodyS.copyWith(
                  color: AppColors.textDim,
                  height: 1.4,
                ),
              ),
            ],
            if (chip != null) ...[
              const SizedBox(height: 10),
              // A chip is one line: at a large text size it shrinks to the card.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: WardChip(
                  label: chip,
                  tone: chip == CaptainsLogCopy.chipNeedsMore
                      ? WardChipTone.neutral
                      : WardChipTone.gold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
