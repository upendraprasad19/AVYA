import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../services/coach_ask.dart';
import 'chat_bubble.dart' show coachBubbleMaxWidth;
import 'coach_backdrop.dart';

/// The words in a coach message that is more than text.
final TextStyle coachAskText = AppTypography.body.copyWith(
  fontSize: 15,
  height: 1.42,
  color: AppColors.textPrimary,
);

/// The coach's own bubble, for a message that holds more than text.
class CoachBubbleFrame extends StatelessWidget {
  const CoachBubbleFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: coachBubbleMaxWidth(context)),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: AppColors.cardTop,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(2),
            topRight: Radius.circular(6),
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(6),
          ),
          border: Border.all(color: AppColors.line2),
        ),
        child: child,
      ),
    ),
  );
}

/// What the coach proposes ([child]), its [question], and the two answers.
class CoachAskBubble extends StatelessWidget {
  const CoachAskBubble({
    super.key,
    required this.child,
    required this.question,
    required this.yes,
    required this.onYes,
    required this.onNo,
    this.busy = false,
    this.yesKey,
    this.noKey,
  });

  final Widget child;
  final String question;
  final String yes;
  final VoidCallback onYes;
  final VoidCallback onNo;

  /// The yes is being carried out: both buttons wait.
  final bool busy;
  final Key? yesKey;
  final Key? noKey;

  @override
  Widget build(BuildContext context) => CoachBubbleFrame(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: 8),
        Text(question, style: coachAskText),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            CoachAskButton(
              key: yesKey,
              label: yes,
              filled: true,
              busy: busy,
              onTap: busy ? null : onYes,
            ),
            CoachAskButton(
              key: noKey,
              label: kCoachNo,
              onTap: busy ? null : onNo,
            ),
          ],
        ),
      ],
    ),
  );
}

/// An answer: gold for yes, an outline for the rest.
class CoachAskButton extends StatelessWidget {
  const CoachAskButton({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.busy = false,
    this.semanticsLabel,
    this.color = AppColors.textPrimary,
  });

  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool busy;
  final String? semanticsLabel;

  /// The words and the outline of a button that is not [filled].
  final Color color;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final ink = filled ? AppColors.bgDeep : color;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.sharp),
      side: filled
          ? BorderSide.none
          : BorderSide(color: color.withValues(alpha: 0.35)),
    );
    return Semantics(
      button: true,
      enabled: !off,
      label: semanticsLabel ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        opacity: off && !busy ? 0.5 : 1,
        child: Material(
          color: filled ? AppColors.accent : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  // The words keep their room while the spinner turns.
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: busy ? 0 : 1,
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: AppTypography.body.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                            color: ink,
                          ),
                        ),
                      ),
                      if (busy)
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: ink,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One small line where a question stood, once it is answered.
class CoachQuietLine extends StatelessWidget {
  const CoachQuietLine({
    super.key,
    required this.text,
    this.icon,
    this.color = AppColors.textDim,
  });

  final String text;
  final IconData? icon;

  /// Of the icon; the words stay [AppColors.textDim] unless there is one.
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: coachBubbleMaxWidth(context)),
        child: CoachGround(
          radius: AppRadius.sharp,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, size: 16, color: color),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    text,
                    style: AppTypography.bodyM.copyWith(
                      height: 1.35,
                      color: icon == null
                          ? AppColors.textDim
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
