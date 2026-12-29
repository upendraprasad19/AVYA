import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';
import 'package:icanbefitter/shared/widgets/tap_scale.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_whole_words.dart';

/// Today's workout split card. Two-column 50/50 layout (founder 2026-06-06 —
/// the prior 60/40 clipped the macro labels to "PRO…" / "STE…"; the even split
/// gives the right column enough width to show PROTEIN / STEPS in full):
/// * **Left (50):** phase chip + meta eyebrow + Fraunces 24 title (maxLines:2)
///   with italic-gold pace mode separated by a mid-dot. CTA below:
///   START button (active), or a DONE pill with VIEW CARD in the same button and row (completed; one pill
///   shape for both, 9b4d3e), or
///   REST DAY badge (rest day). Best-lift line below CTA on completion.
/// * **Right (50):** 3 stacked macro tiles (FUEL / PROTEIN / STEPS).
///   Each tile: eyebrow LEFT + inline number RIGHT on row 1, full-width
///   bar on row 2. Number format: `1820/2983` (no spaces), `g` suffix
///   for protein, `k` abbreviation for step targets ≥1000.
class TodayWorkoutCard extends StatelessWidget {
  final String? workoutTag;
  final String workoutName;
  final String? workoutMode;
  /// Null prints no minutes (a DONE day with no recorded time, 60e11c).
  final int? durationMin;
  final int exerciseCount;
  final VoidCallback onStart;

  final double caloriesCurrent;
  final double caloriesTarget;
  final double proteinCurrent;
  final double proteinTarget;
  final int steps;
  final int stepsGoal;

  /// Stands in the STEPS row instead of the count; see [stepsTileNote].
  final String? stepsNote;

  final bool isRestDay;

  /// Under RECOVERY: when the next session is (`nextSessionLabel`). Null = nothing.
  final String? nextSession;
  final bool isDone;
  // Obs 5 follow-up (diagnose 6c2f91) — a live, unfinished session already
  // exists (ActiveWorkoutData.hasInProgressSession). Swaps the START label
  // to RESUME so the user isn't tempted to re-tap START and silently
  // discard it via beginWorkoutWithReadiness's guard.
  final bool isInProgress;

  final double? totalVolumeKg;
  final String? bestLift;
  final VoidCallback? onViewCard;

  /// Opens Nutrition from the FUEL and PROTEIN rows (the Meals quick action's
  /// route). Null = those rows are not tappable.
  final VoidCallback? onNutritionTap;

  /// Opens the health-sync sheet from the STEPS row. Null = not tappable.
  final VoidCallback? onStepsTap;

  /// The usual workout time in words, printed before the minutes. Null = none.
  final String? usualTime;

  const TodayWorkoutCard({
    super.key,
    this.usualTime,
    this.workoutTag,
    required this.workoutName,
    this.workoutMode,
    this.durationMin = 55,
    this.exerciseCount = 6,
    required this.onStart,
    this.caloriesCurrent = 0,
    this.caloriesTarget = 2400,
    this.proteinCurrent = 0,
    this.proteinTarget = 184,
    this.steps = 0,
    this.stepsGoal = AppConstants.defaultDailyStepGoal,
    this.stepsNote,
    this.isRestDay = false,
    this.nextSession,
    this.isDone = false,
    this.isInProgress = false,
    this.totalVolumeKg,
    this.bestLift,
    this.onViewCard,
    this.onNutritionTap,
    this.onStepsTap,
  });

  @override
  Widget build(BuildContext context) {
    // APK Test #12 / Task B-2 — height equalization.
    // Pre-fix the Row had `crossAxisAlignment: CrossAxisAlignment.start`
    // which only top-aligns the children but DOES NOT force them to
    // share the Row's intrinsic height. Combined with `_MacroColumn`'s
    // `mainAxisSize: MainAxisSize.min`, the macro card collapsed to the
    // sum of its 3 rows while the hero card pushed the START CTA via
    // `mainAxisAlignment: spaceBetween` to the row's tallest extent —
    // producing a visible height mismatch (founder feedback 2026-05-06).
    // `CrossAxisAlignment.stretch` makes both children fill the IntrinsicHeight.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left column (50%).
          Expanded(
            flex: 50,
            child: _HeroCard(
              usualTime: usualTime,
              workoutTag: workoutTag,
              workoutName: workoutName,
              workoutMode: workoutMode,
              durationMin: durationMin,
              exerciseCount: exerciseCount,
              isRestDay: isRestDay,
              nextSession: nextSession,
              isDone: isDone,
              isInProgress: isInProgress,
              totalVolumeKg: totalVolumeKg,
              bestLift: bestLift,
              onStart: onStart,
              onViewCard: onViewCard,
            ),
          ),
          const SizedBox(width: 8),
          // Right column (50%) — 3 stacked macro tiles.
          Expanded(
            flex: 50,
            child: _MacroColumn(
              caloriesCurrent: caloriesCurrent.round(),
              caloriesTarget: caloriesTarget.round(),
              proteinCurrent: proteinCurrent.round(),
              proteinTarget: proteinTarget.round(),
              stepsCurrent: steps,
              stepsTarget: stepsGoal,
              stepsNote: stepsNote,
              onNutritionTap: onNutritionTap,
              onStepsTap: onStepsTap,
            ),
          ),
        ],
      ),
    );
  }

  /// Abbreviates a number to `Nk` when it is ≥ 1000, otherwise returns the
  /// raw integer string. Used for STEPS target display.
  static String _abbreviateK(int n) =>
      n >= 1000 ? '${(n / 1000).toStringAsFixed(0)}k' : '$n';
}

// ── Left hero card ─────────────────────────────────────────────────────
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.usualTime,
    required this.workoutTag,
    required this.workoutName,
    required this.workoutMode,
    required this.durationMin,
    required this.exerciseCount,
    required this.isRestDay,
    required this.nextSession,
    required this.isDone,
    required this.isInProgress,
    required this.totalVolumeKg,
    required this.bestLift,
    required this.onStart,
    required this.onViewCard,
  });

  final String? usualTime;
  final String? nextSession;
  final String? workoutTag;
  final String workoutName;
  final String? workoutMode;
  final int? durationMin;
  final int exerciseCount;
  final bool isRestDay;
  final bool isDone;
  final bool isInProgress;
  final double? totalVolumeKg;
  final String? bestLift;
  final VoidCallback onStart;
  final VoidCallback? onViewCard;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border.all(
          color: AppColors.accent.withValues(alpha: 0.33),
        ),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Phase chip + meta eyebrow.
              Row(
                children: [
                  if (workoutTag != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.27),
                        ),
                      ),
                      child: Text(
                        workoutTag!,
                        style: AppTypography.monoXs.copyWith(
                          fontSize: 8,
                          color: AppColors.accent,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (workoutMode != null && workoutTag != null)
                    const SizedBox(width: 6),
                  if (workoutMode != null)
                    Flexible(
                      child: Text(
                        workoutMode!,
                        style: AppTypography.monoXs.copyWith(
                          fontSize: 8,
                          color: AppColors.textMute,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              // Workout name — Fraunces 24 w600. Three lines, so that names
              // like "FULL BODY + CORE" are not cut on a phone 360 wide.
              // When [workoutMode] is set (e.g. "Relaxed"), it follows the
              // workout name on the same line separated by a mid-dot with
              // italic-gold emphasis.
              // APK Test #12 / Task B-1 \u2014 workoutMode label removed from
              // this title row. Pre-fix the mode word ("Relaxed") rendered
              // twice: once in the top mono row alongside PHASE chip,
              // again here as italic-gold. Mono row top-right is the
              // single source of truth now.
              WardWholeWords(
                child: Text(
                  workoutName,
                  maxLines: textRoomIsTight(context) ? 4 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleL.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (isRestDay && nextSession != null) ...[
                const SizedBox(height: 6),
                Text(
                  nextSession!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.textDim,
                    letterSpacing: 1,
                  ),
                ),
              ],
              // 60e11c: each part is printed only when it exists. A planned
              // day always has both (unchanged); a DONE day with no recorded
              // time prints the count alone, never "0 MIN".
              if (!isRestDay &&
                  (exerciseCount > 0 || (isDone && durationMin != null))) ...[
                const SizedBox(height: 6),
                // A Wrap, so a narrow card moves the count to a second line
                // instead of overflowing.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (usualTime != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          usualTime!,
                          style: AppTypography.monoXs.copyWith(
                            color: AppColors.accent,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    if (durationMin != null)
                      Text(
                        '\u23F1 $durationMin MIN',
                        style: AppTypography.monoXs.copyWith(
                          color: AppColors.textDim,
                          letterSpacing: 1,
                        ),
                      ),
                    if (durationMin != null && exerciseCount > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '\u00B7',
                        style: AppTypography.monoXs
                            .copyWith(color: AppColors.textGhost),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (exerciseCount > 0)
                      Text(
                        '$exerciseCount EX',
                        style: AppTypography.monoXs.copyWith(
                          color: AppColors.textDim,
                          letterSpacing: 1,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          // _HeroCta fills the column's full width: START and DONE are the
          // same full-width pill (_CtaPill); REST DAY shrinks to content via
          // mainAxisSize: MainAxisSize.min internally.
          _HeroCta(
            isRestDay: isRestDay,
            isDone: isDone,
            isInProgress: isInProgress,
            totalVolumeKg: totalVolumeKg,
            bestLift: bestLift,
            onStart: onStart,
            onViewCard: onViewCard,
          ),
        ],
      ),
    );
  }

}

class _HeroCta extends StatelessWidget {
  const _HeroCta({
    required this.isRestDay,
    required this.isDone,
    required this.isInProgress,
    required this.totalVolumeKg,
    required this.bestLift,
    required this.onStart,
    required this.onViewCard,
  });
  final bool isRestDay;
  final bool isDone;
  final bool isInProgress;
  final double? totalVolumeKg;
  final String? bestLift;
  final VoidCallback onStart;
  final VoidCallback? onViewCard;

  @override
  Widget build(BuildContext context) {
    if (isRestDay) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.bgRaise,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(color: AppColors.line2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'REST DAY',
                  style: AppTypography.mono.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (isDone) {
      // Completed state. Founder 2026-12-09 (diagnose 9b4d3e): DONE and VIEW
      // CARD are ONE button, one row: the same gold pill START uses (shared
      // [_CtaPill], so the two states match in width, height and shape), a
      // larger "DONE" and a smaller "VIEW CARD" inside it. The row scales
      // down on a narrow card instead of clipping or wrapping (it read "VIE…"
      // and then sat as a second row under the chip). With no card to open
      // the pill is plain and the VIEW CARD part is not drawn.
      // Best-lift text sits on its own line below -- never inline.
      final bestLiftLine = bestLift ??
          ((totalVolumeKg ?? 0) >= 0.5
              ? '${totalVolumeKg!.toStringAsFixed(0)} kg vol'
              : null);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: onViewCard != null,
            label: onViewCard != null ? 'Done. View workout card' : 'Done',
            excludeSemantics: true,
            onTap: onViewCard,
            child: TapScale(
              onTap: onViewCard,
              child: _CtaPill(
                key: const ValueKey('today_done_view_card'),
                child: _DoneLabel(showViewCard: onViewCard != null),
              ),
            ),
          ),
          if (bestLiftLine != null) ...[
            const SizedBox(height: 12),
            Text(
              bestLiftLine,
              style: AppTypography.bodyS.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ],
      );
    }

    // START button: the same pill as DONE (full width of the left column).
    return TapScale(
      onTap: onStart,
      child: _CtaPill(
        key: const ValueKey('today_start_pill'),
        // The same scale-down as the DONE row (review of 9b4d3e): at a very
        // narrow card or a large text size neither state overflows.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.play_arrow,
                size: 14,
                color: AppColors.bgDeep,
              ),
              const SizedBox(width: 5),
              Text(
                isInProgress ? 'RESUME' : 'START',
                maxLines: 1,
                softWrap: false,
                style: AppTypography.mono.copyWith(
                  color: AppColors.bgDeep,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The label inside the DONE pill: a check icon and a larger "DONE" and, beside
/// it on the SAME row, a smaller "VIEW CARD →". The row scales down to fit, but never
/// below [minScale]: when the pill is too narrow (a small phone, a large OS
/// text size) the VIEW CARD part is left out instead of being drawn as
/// unreadable specks. The whole pill stays the button either way, and its
/// screen-reader label still says "View workout card".
class _DoneLabel extends StatelessWidget {
  const _DoneLabel({required this.showViewCard});

  final bool showViewCard;

  /// The smallest scale the row may be drawn at, by width OR height (JetBrains
  /// Mono 9 px x 0.8 is about 7 px). Founder-checked: never specks.
  static const double minScale = 0.8;
  static const double _gap = 6;
  static const double _iconSize = 13;
  static const double _iconGap = 4;

  TextStyle get _doneStyle => AppTypography.mono.copyWith(
        fontSize: 12,
        letterSpacing: 1.2,
        color: AppColors.bgDeep,
        fontWeight: FontWeight.w900,
      );

  TextStyle get _viewStyle => AppTypography.mono.copyWith(
        fontSize: 9,
        letterSpacing: 0.6,
        color: AppColors.bgDeep,
        fontWeight: FontWeight.w800,
      );

  static Size _size(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }

  /// The width of the check icon, its gap and the word "DONE" ([wordWidth]).
  @visibleForTesting
  static double doneLabelWidth(double wordWidth) =>
      _iconSize + _iconGap + wordWidth;

  /// Whether the VIEW CARD part fits at [minScale] or better. The row is drawn
  /// by a FittedBox, whose scale is the SMALLER of the width ratio and the
  /// height ratio, so both count (a large OS text size makes the row taller
  /// than the pill's fixed content height before it makes it too wide). A
  /// non-finite limit is no limit.
  @visibleForTesting
  static bool viewCardFits({
    required double availableWidth,
    required double availableHeight,
    required double doneWidth,
    required double viewWidth,
    required double rowHeight,
  }) {
    final naturalWidth = doneWidth + _gap + viewWidth;
    final widthRatio =
        availableWidth.isFinite ? availableWidth / naturalWidth : double.infinity;
    final heightRatio = availableHeight.isFinite && rowHeight > 0
        ? availableHeight / rowHeight
        : double.infinity;
    return (widthRatio < heightRatio ? widthRatio : heightRatio) >= minScale;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        var withView = showViewCard;
        if (withView) {
          final word = _size('DONE', _doneStyle, scaler);
          final view = _size('VIEW CARD →', _viewStyle, scaler);
          final tallest = [word.height, view.height, _iconSize]
              .reduce((a, b) => a > b ? a : b);
          withView = viewCardFits(
            availableWidth: constraints.maxWidth,
            availableHeight: constraints.maxHeight,
            doneWidth: doneLabelWidth(word.width),
            viewWidth: view.width,
            rowHeight: tallest,
          );
        }
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // The check is an ICON, not the "✓" glyph: JetBrains Mono has no
              // such glyph, so the browser fell back to another font whose
              // height made the 0.8 floor drop VIEW CARD at a normal width
              // (founder, 2026-12-09). The text is all JetBrains Mono (every
              // letter and the arrow are exactly 0.6 em wide), so the row's
              // size is exact. START uses an icon the same way.
              const Icon(Icons.check, size: _iconSize, color: AppColors.bgDeep),
              const SizedBox(width: _iconGap),
              Text('DONE', maxLines: 1, softWrap: false, style: _doneStyle),
              if (withView) ...[
                const SizedBox(width: _gap),
                Text('VIEW CARD →',
                    maxLines: 1, softWrap: false, style: _viewStyle),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The one gold button shape of the Today card's bottom row: START / RESUME
/// and DONE (with VIEW CARD) are drawn inside it, so the two states always
/// match in width, height, padding and corner.
class _CtaPill extends StatelessWidget {
  const _CtaPill({super.key, required this.child});
  final Widget child;

  /// The label's height. FIXED, on purpose: both states are exactly
  /// `contentHeight + 2 x 9` = 36 px tall at any text size (their label rows
  /// scale down inside it), and a tight height answers the card's
  /// `IntrinsicHeight` without asking [_DoneLabel]'s `LayoutBuilder`, which
  /// cannot be measured that way.
  static const double contentHeight = 18;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(AppRadius.sharp),
      ),
      child: SizedBox(height: contentHeight, child: child),
    );
  }
}

// ── Right-column macro column (3 stacked tiles: FUEL / PROTEIN / STEPS) ──
class _MacroColumn extends StatelessWidget {
  const _MacroColumn({
    required this.caloriesCurrent,
    required this.caloriesTarget,
    required this.proteinCurrent,
    required this.proteinTarget,
    required this.stepsCurrent,
    required this.stepsTarget,
    this.stepsNote,
    this.onNutritionTap,
    this.onStepsTap,
  });

  final VoidCallback? onNutritionTap;
  final VoidCallback? onStepsTap;
  final int caloriesCurrent;
  final int caloriesTarget;
  final int proteinCurrent;
  final int proteinTarget;
  final int stepsCurrent;
  final int stepsTarget;
  final String? stepsNote;

  @override
  Widget build(BuildContext context) {
    double safePct(num n, num d) =>
        d > 0 ? (n / d).clamp(0.0, 1.0).toDouble() : 0.0;

    // Test #10 obs 4 — three-tile right column collapsed into ONE
    // bordered container. Rows separated by hairline `--line2` dividers
    // instead of the old 10px gaps. Bullet glyphs (◇ ◆ ▲) carry the
    // gold accent without per-row borders.
    // Material (not a decorated Container) so each row's InkWell ripple paints
    // ABOVE the card colour; border and corners are as before. Each row is an
    // Expanded third, so the whole third is the tap target.
    return Material(
      color: AppColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppRadius.cardS),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _MacroRow(
              rowKey: const ValueKey('macro_row_fuel'),
              semanticLabel:
                  'Fuel, $caloriesCurrent of $caloriesTarget kilocalories',
              semanticHint: 'Opens Nutrition',
              bullet: '◇', // ◇
              label: 'FUEL',
              currentLabel: '$caloriesCurrent',
              targetLabel: '/$caloriesTarget',
              progress: safePct(caloriesCurrent, caloriesTarget),
              // Fuel only: past the target the bar turns amber (never red;
              // protein past target is good news and keeps the gold).
              barColor: caloriesTarget > 0 && caloriesCurrent > caloriesTarget
                  ? AppColors.warn
                  : AppColors.accent,
              onTap: onNutritionTap,
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.line2),
          Expanded(
            child: _MacroRow(
              rowKey: const ValueKey('macro_row_protein'),
              semanticLabel:
                  'Protein, $proteinCurrent of $proteinTarget grams',
              semanticHint: 'Opens Nutrition',
              bullet: '◆', // ◆
              label: 'PROTEIN',
              currentLabel: '$proteinCurrent',
              // No unit: the label already says PROTEIN, and a trailing "g"
              // broke the shared right edge.
              targetLabel: '/$proteinTarget',
              progress: safePct(proteinCurrent, proteinTarget),
              onTap: onNutritionTap,
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.line2),
          Expanded(
            child: _MacroRow(
              rowKey: const ValueKey('macro_row_steps'),
              semanticLabel: stepsNote == null
                  ? 'Steps, $stepsCurrent of $stepsTarget'
                  : 'Steps, not connected',
              semanticHint: 'Opens health sync settings',
              bullet: '▲', // ▲
              label: 'STEPS',
              currentLabel: stepsNote == null
                  ? TodayWorkoutCard._abbreviateK(stepsCurrent)
                  : '',
              targetLabel: stepsNote ??
                  '/${TodayWorkoutCard._abbreviateK(stepsTarget)}',
              progress: safePct(stepsCurrent, stepsTarget),
              onTap: onStepsTap,
            ),
          ),
        ],
      ),
    );
  }
}

class _MacroRow extends StatelessWidget {
  const _MacroRow({
    required this.rowKey,
    required this.semanticLabel,
    this.semanticHint,
    required this.bullet,
    required this.label,
    required this.currentLabel,
    required this.targetLabel,
    required this.progress,
    this.barColor = AppColors.accent,
    this.onTap,
  });

  final ValueKey<String> rowKey;

  /// What a screen reader says for the whole row (the glyph and the bare
  /// "545/2123" are not words); `excludeSemantics` drops the drawn text.
  final String semanticLabel;
  final String? semanticHint;
  final Color barColor;
  final VoidCallback? onTap;

  final String bullet;
  final String label;
  final String currentLabel;
  final String targetLabel;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      hint: onTap != null ? semanticHint : null,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Center(child: _content()),
      ),
    );
  }

  Widget _content() {
    return Padding(
      // 7, not 8: with the 6 px bar the column's own minimum height was 4 px
      // over the rest-day hero (card 124 -> 128). The rows are Expanded thirds,
      // so on a taller hero this padding changes nothing visible.
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                bullet,
                style: const TextStyle(
                  color: AppColors.accent,
                  fontSize: 12,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              // diagnose c9e0a4 (2026-05-30): label + number must shrink to fit
              // the narrow right-column macro tile, not overflow (RenderFlex
              // right-overflow 12/29/9.5px on Home Today card). Label ellipsizes;
              // the number scales down via FittedBox so it never clips.
              // Label and number get FIXED slots (5 : 6 of the row after the
              // bullet and the gap), both scaling down inside their slot. A
              // Flexible label left its unused share as slack, so the number
              // slot stopped short of the right edge and FUEL's number was
              // squeezed; here every row has the identical number slot, flush
              // right, and nothing can overflow at any width. No LayoutBuilder
              // (the card sits under an IntrinsicHeight).
              Expanded(
                flex: 5,
                child: FittedBox(
                  key: ValueKey('${rowKey.value}_label'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.monoXs.copyWith(
                      fontSize: 10,
                      letterSpacing: 1.2,
                      color: AppColors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              // OBS-1 — a greedy Spacer() (flex:1) competed with both Flexibles
              // (label + number), squeezing each to ~1/3 width and tipping the
              // macro tile into a 2.5-15px right-overflow at ~390px. A fixed gap
              // lets the label + number share the remaining width and fit.
              const SizedBox(width: 8),
              // Expanded (tight), not Flexible: a loose slot shrinks to the
              // number's own width, so the row packed LEFT and each number
              // ended at a different x. Tight + centerRight = one right edge.
              Expanded(
                flex: 6,
                child: FittedBox(
                  key: ValueKey('${rowKey.value}_number'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: RichText(
                    maxLines: 1,
                    text: TextSpan(
                      style: AppTypography.titleL.copyWith(
                        fontSize: 16,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                      children: [
                        TextSpan(text: currentLabel),
                        TextSpan(
                          text: targetLabel,
                          style: const TextStyle(
                            color: AppColors.textDim,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // 6 px (was 4, the Wardroom progress bar spec); the track is `line2`
          // because `input` on the card colour was almost invisible.
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.line2,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// OI-776: what the STEPS row says while no steps can come, instead of "0/10k",
/// or null for the count. Step sync is a switch of the phone, off after every
/// new install, and the row read as a day without a step. The words are those of
/// the button in the sheet that the row opens (`BiometricSyncCard`). Steps that
/// came another way (a restore) are shown.
String? stepsTileNote(
        {required int steps, required bool syncOn, bool web = kIsWeb}) =>
    stepsAreKnown(steps: steps, syncOn: syncOn)
        ? null
        : (web ? 'APP ONLY' : 'CONNECT');

/// Test seam for [_DoneLabel.viewCardFits] (the 0.8 floor), so a test pins the
/// boundary without building a widget.
@visibleForTesting
bool debugTodayCardViewCardFits({
  required double availableWidth,
  required double availableHeight,
  required double doneWidth,
  required double viewWidth,
  required double rowHeight,
}) =>
    _DoneLabel.viewCardFits(
      availableWidth: availableWidth,
      availableHeight: availableHeight,
      doneWidth: doneWidth,
      viewWidth: viewWidth,
      rowHeight: rowHeight,
    );

/// Test seam for [_DoneLabel.doneLabelWidth].
@visibleForTesting
double debugTodayCardDoneLabelWidth(double wordWidth) =>
    _DoneLabel.doneLabelWidth(wordWidth);
