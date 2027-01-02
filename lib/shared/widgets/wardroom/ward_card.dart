import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';

/// Wardroom card variants:
///
/// * [WardCardVariant.standard] — `card` bg, 1-px neutral `line2` border.
/// * [WardCardVariant.hero] — `cardTop` bg, 1-px gold border at 33%
///   alpha. Reserved for featured blocks and today-focus cards.
/// * [WardCardVariant.edged] — `card` bg with the same gold border: a Home
///   card that asks or offers something.
/// * [WardCardVariant.inset] — `bgRaise` bg, no border. Used for rails
///   inside other cards (nested input strips, log lines).
enum WardCardVariant { standard, hero, edged, inset }

class WardCard extends StatelessWidget {
  const WardCard({
    super.key,
    required this.child,
    this.variant = WardCardVariant.standard,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.margin,
    this.constraints,
    this.clips = false,
  });

  final Widget child;
  final WardCardVariant variant;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  final VoidCallback? onTap;

  /// Of the card itself, [margin] not counted.
  final BoxConstraints? constraints;

  /// Cuts the child at the round corners, for rows that paint to the edge.
  final bool clips;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Border? border;
    switch (variant) {
      case WardCardVariant.hero:
        bg = AppColors.cardTop;
        border = Border.all(
          color: AppColors.accent.withValues(alpha: 0.33),
        );
        break;
      case WardCardVariant.edged:
        bg = AppColors.card;
        border = Border.all(
          color: AppColors.accent.withValues(alpha: 0.33),
        );
        break;
      case WardCardVariant.inset:
        bg = AppColors.bgRaise;
        border = null;
        break;
      case WardCardVariant.standard:
        bg = AppColors.card;
        border = Border.all(color: AppColors.line2);
        break;
    }

    final body = Container(
      padding: padding,
      constraints: constraints,
      clipBehavior: clips ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: bg,
        border: border,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: child,
    );

    final wrapped = onTap == null
        ? body
        : Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: onTap,
              child: body,
            ),
          );

    return margin == null ? wrapped : Padding(padding: margin!, child: wrapped);
  }
}
