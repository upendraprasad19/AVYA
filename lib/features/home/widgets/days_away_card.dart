// Home while something stands between the user and the plan: sick days (first
// month 3b), days without a gym (3c).

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

class DaysAwayCard extends StatefulWidget {
  const DaysAwayCard({
    super.key,
    required this.eyebrow,
    required this.title,
    this.lines = const [],
    this.more,
    required this.end,
  });

  final String eyebrow;
  final String title;
  final List<String> lines;

  /// The label and the work of a button.
  final (String, Future<void> Function())? more;
  final (String, Future<void> Function()) end;

  @override
  State<DaysAwayCard> createState() => _DaysAwayCardState();
}

class _DaysAwayCardState extends State<DaysAwayCard> {
  bool _busy = false;

  Future<void> _do(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _button((String, Future<void> Function()) button, WardButtonVariant variant) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: WardButton(
          label: button.$1,
          variant: variant,
          onPressed: _busy ? null : () => _do(button.$2),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(
            AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.cardM),
          border: Border.all(color: AppColors.info.withValues(alpha: 0.33)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.eyebrow,
                style: AppTypography.mono
                    .copyWith(color: AppColors.info, letterSpacing: 2)),
            const SizedBox(height: 4),
            Text(widget.title, style: AppTypography.h3),
            for (final line in widget.lines)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(line,
                    style:
                        AppTypography.body.copyWith(color: AppColors.textDim)),
              ),
            if (widget.more case final more?)
              _button(more, WardButtonVariant.ghost),
            _button(widget.end, WardButtonVariant.outline),
          ],
        ),
      );
}
