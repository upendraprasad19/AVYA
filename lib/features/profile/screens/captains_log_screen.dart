// AS2b1 (OI-299): the Captain's Log: what the user's own logs say about them,
// each entry with how much data stands behind it. Built only from Hive (the
// reads are synchronous, so there is no loading state). Free for every user.
// Opened from REPORTS on Profile, behind `enable_captains_log`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/captains_log_provider.dart';
import '../services/captains_log.dart';
import '../widgets/captains_log/captains_log_entry_card.dart';

class CaptainsLogScreen extends ConsumerWidget {
  const CaptainsLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(captainsLogProvider) ?? const CaptainsLog([]);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          key: const Key('captains_log_back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.go('/profile'),
        ),
        title: Text(
          CaptainsLogCopy.title,
          style: AppTypography.body.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              log.hasKnown
                  ? CaptainsLogCopy.introKnown
                  : CaptainsLogCopy.introEmpty,
              style: AppTypography.bodyM
                  .copyWith(color: AppColors.textDim, height: 1.4),
            ),
            const SizedBox(height: 14),
            for (final entry in log.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: CaptainsLogEntryCard(
                  key: ValueKey('captains_log_${entry.kind.name}'),
                  entry: entry,
                ),
              ),
            if (log.hasFailed)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: WardButton(
                  key: const Key('captains_log_retry'),
                  label: CaptainsLogCopy.tryAgain,
                  variant: WardButtonVariant.outline,
                  onPressed: () {
                    ref.invalidate(nutritionHistoryProvider);
                    ref.invalidate(captainsLogProvider);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
