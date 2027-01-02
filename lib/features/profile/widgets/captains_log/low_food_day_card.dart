import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../providers/daily_burn_provider.dart';
import '../../providers/low_food_days_provider.dart';
import '../../services/low_food_days.dart';
import '../stopped_proposals.dart' show showProposalLine;

/// Under the burn entry: one day logged so low that only the user knows whether
/// it was all they ate, the newest first. Nothing while there is none.
class LowFoodDayCard extends ConsumerStatefulWidget {
  const LowFoodDayCard({super.key});

  @override
  ConsumerState<LowFoodDayCard> createState() => _LowFoodDayCardState();
}

class _LowFoodDayCardState extends ConsumerState<LowFoodDayCard> {
  bool _saving = false;

  Future<void> _answer(LowFoodDay day, {required bool all}) async {
    if (_saving) return;
    setState(() => _saving = true);
    final kept =
        await ref.read(lowFoodDaysProvider.notifier).answer(day, all: all);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!kept) {
      showProposalLine(context, CaptainsLogCopy.lowDayNotSaved, tone: WardMessageTone.bad);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ask = ref.watch(lowDaysToAskProvider);
    if (ask.isEmpty) return const SizedBox.shrink();
    final day = ask.first;
    Widget button(String key, String label, {required bool all}) =>
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: WardButton(
            key: Key(key),
            label: label,
            variant: WardButtonVariant.outline,
            onPressed: _saving ? null : () => _answer(day, all: all),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WardCard(
        key: const Key('low_food_day_card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              CaptainsLogCopy.lowDayQuestion(day.kcal, day.date),
              style: AppTypography.bodyM
                  .copyWith(color: AppColors.textPrimary, height: 1.4),
            ),
            const SizedBox(height: 12),
            button('low_food_day_all', CaptainsLogCopy.lowDayAll, all: true),
            const SizedBox(height: 8),
            button('low_food_day_missed', CaptainsLogCopy.lowDayMissed,
                all: false),
            if (ask.length > 1) ...[
              const SizedBox(height: 10),
              Text(
                CaptainsLogCopy.lowDaysMore(ask.length - 1),
                style: AppTypography.bodyS
                    .copyWith(color: AppColors.textDim, height: 1.4),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
