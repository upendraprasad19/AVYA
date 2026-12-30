import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import '../../services/captains_log.dart';
import '../../services/captains_log_text.dart';

/// One entry of the Captain's Log: title, what the logs say, one detail line
/// and how much data stands behind it. One that cannot be shown yet (AS4a-2):
/// what it will tell, the number known so far, a bar while it counts days, and how far it is. One
/// semantics node wherever it is drawn.
class CaptainsLogEntryCard extends StatelessWidget {
  const CaptainsLogEntryCard(
      {super.key, required this.entry, this.logsBack = true});

  final CaptainsLogEntry entry;

  /// False while the account's rows may not be on this phone yet: an entry with
  /// nothing counted then says only what it will tell, never "0 of 14".
  final bool logsBack;

  @override
  Widget build(BuildContext context) {
    final text = captainsLogTextOf(entry);
    final known = entry.state == CaptainsLogState.known;
    final progress = entry.progress;
    final tells = text.tells;
    final unsure = !logsBack && tells != null && (progress?.have ?? 0) == 0;
    final lines = unsure ? const <String>[] : text.lines;
    final detail = unsure ? null : text.detail;
    final soFar = unsure ? null : text.soFar;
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
            if (tells != null) ...[
              Text(
                tells,
                style: AppTypography.bodyM.copyWith(
                  color: AppColors.textPrimary,
                  height: 1.4,
                ),
              ),
              if (!unsure) const SizedBox(height: 8),
            ],
            if (soFar != null) ...[
              Text(
                soFar,
                style: AppTypography.bodyM.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (progress != null && progress.have > 0) ...[
              if (entry.kind == CaptainsLogKind.dailyBurn) ...[
                Text(
                  CaptainsLogCopy.burnBarHeading,
                  style: AppTypography.bodyS.copyWith(
                    color: AppColors.textDim,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              WardBar(pct: progress.have / progress.need),
              const SizedBox(height: 8),
            ],
            for (final line in lines)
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
                child: WardChip(label: chip, tone: WardChipTone.gold),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
