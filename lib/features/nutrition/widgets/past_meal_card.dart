import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../services/past_meals.dart';

/// One meal slot of a past day: view only. A tap opens its foods; the one
/// action is to log it again TODAY. No status colour on purpose: a day over
/// target looks like any other (docs/superpowers/specs/
/// 2026-12-24-meal-history-by-day-design.md, anti-goals).
class PastMealCard extends StatelessWidget {
  const PastMealCard({
    super.key,
    required this.slot,
    required this.open,
    required this.onToggle,
    required this.onRelog,
  });

  final PastSlot slot;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onRelog;

  static final _eyebrow = AppTypography.mono.copyWith(
    fontWeight: FontWeight.w700,
    color: AppColors.accent,
  );
  static final _number =
      AppTypography.body.copyWith(fontSize: 13, fontFeatures: const [
    FontFeature.tabularFigures(),
  ]);

  @override
  Widget build(BuildContext context) {
    final label = slot.slot.toUpperCase();
    if (slot.foods.isEmpty) {
      return Semantics(
        container: true,
        child: Container(
          decoration: _box(AppColors.line2, null),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: _eyebrow.copyWith(color: AppColors.textMute)),
              ),
              Text('Nothing logged',
                  style:
                      AppTypography.bodySm.copyWith(color: AppColors.textDim)),
            ],
          ),
        ),
      );
    }
    final at = slot.firstLoggedAt?.toLocal();
    return Container(
      decoration: _box(
          open ? AppColors.accent.withValues(alpha: 0.33) : AppColors.line2,
          AppColors.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Shrinks with large text on a narrow phone; the
                        // calories beside it stay whole.
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(label, style: _eyebrow),
                                if (at != null) ...[
                                  const SizedBox(width: 10),
                                  Text(
                                    '· ${clockWords(clockOfMinute(at.hour * 60 + at.minute))}',
                                    style: AppTypography.monoXs
                                        .copyWith(color: AppColors.textGhost),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${slot.kcal} kcal',
                          style: AppTypography.mono.copyWith(
                            fontSize: 12,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            slot.foods.map((f) => f.name).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySm
                                .copyWith(color: AppColors.textDim),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(open ? Icons.expand_less : Icons.expand_more,
                            size: 18, color: AppColors.textDim),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open) _foods(),
        ],
      ),
    );
  }

  BoxDecoration _box(Color line, Color? fill) => BoxDecoration(
        color: fill,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(AppRadius.card),
      );

  Widget _foods() {
    final head = AppTypography.monoXs
        .copyWith(letterSpacing: 0.8, color: AppColors.textDim);
    final total = _number.copyWith(
        fontWeight: FontWeight.w600, color: AppColors.accent);
    TableRow row(Widget name, String protein, String kcal, TextStyle style,
            {double top = 9}) =>
        TableRow(children: [
          Padding(padding: EdgeInsets.only(top: top), child: name),
          for (final v in [protein, kcal])
            Padding(
              padding: EdgeInsets.only(top: top, left: 12),
              child: Text(v, textAlign: TextAlign.right, style: style),
            ),
        ]);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.line2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Table(
            columnWidths: const {
              0: FlexColumnWidth(),
              1: IntrinsicColumnWidth(),
              2: IntrinsicColumnWidth(),
            },
            children: [
              row(Text('FOOD', style: head), 'PROTEIN', 'KCAL', head, top: 0),
              for (final f in slot.foods)
                row(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.name, style: _number),
                      if (f.amount != null)
                        Text(f.amount!,
                            style: AppTypography.bodySm
                                .copyWith(color: AppColors.textDim)),
                    ],
                  ),
                  f.protein == null ? '?' : '${f.protein} g',
                  '${f.kcal}',
                  _number,
                ),
              row(Text('Total', style: total), '${slot.protein} g',
                  '${slot.kcal}', total,
                  top: 12),
            ],
          ),
          if (slot.totalDiffers)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('The saved total differs from the foods above.',
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.textDim)),
            ),
          if (slot.relogKeys.isNotEmpty) ...[
            const SizedBox(height: 12),
            WardButton(
              label: '+ LOG AGAIN TODAY',
              variant: WardButtonVariant.outline,
              onPressed: onRelog,
            ),
          ],
        ],
      ),
    );
  }
}
