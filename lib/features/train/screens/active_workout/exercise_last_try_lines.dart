// The LAST / TRY lines under an exercise's header (Batch M2b Task 2). Moved out of
// the card so the tile-led header and the thumb header can both place them; the
// content is the card's old `Builder`, plus an ellipsis on TRY (a bare `Text`
// before) and a line cap on LAST, because the tile layout gives them a column
// of about 165 dp (126 dp at 320 dp).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/cardio_format.dart'
    show formatExactDuration;
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';

import '../../providers/train_provider.dart';
import '../../services/log_exercise_logic.dart';

/// The words of the LAST line, or null for no line: the heaviest set; without a
/// load (O18) the most reps, or the longest hold, in seconds below two minutes.
String? lastLineText(LastPerformanceData last) {
  final load = last.topWeight;
  if (load != null && load > 0) {
    return 'LAST: ${load.toStringAsFixed(1)}KG × '
        '${countLabel(last.topReps ?? '?', 'REP')}';
  }
  final reps = last.bestReps;
  if (reps != null && reps > 0) return 'LAST: ${countLabel(reps, 'REP')}';
  final secs = last.bestSeconds;
  if (secs != null && secs > 0) {
    final time =
        secs < 120 ? '$secs SEC' : formatExactDuration(secs).toUpperCase();
    return 'LAST: $time';
  }
  return null;
}

/// "LAST: 50.0KG × 10 REPS" and "TRY: 52.5KG × 10" for [exerciseName].
///
/// LAST names the heaviest set of the last session, the one TRY starts from;
/// without a load its best set ([lastLineText]).
///
/// [showTry] is `ActiveWorkoutData.showsTry`: no TRY while a session cut is on
/// (⑦b, ⑥ 6-B: it would contradict the reduced prefill) and none in a deload
/// week. The factual LAST line stays. The caller holds the data, so the gate
/// arrives as a plain bool.
class ExerciseLastTryLines extends ConsumerWidget {
  const ExerciseLastTryLines({
    super.key,
    required this.exerciseName,
    required this.showTry,
    required this.fallbackReps,
    this.lastMaxLines = 1,
    this.inline = false,
  });

  final String exerciseName;
  final bool showTry;

  /// The plan's reps: what TRY asks for at a new weight (`tryRepsOf`).
  final String fallbackReps;

  /// The header column passes 2: "LAST: 60.0KG × 8 REPS" is about 152 dp of the
  /// 166 dp column and would lose "REPS" from about 1.1x text scale.
  final int lastMaxLines;

  /// The logging viewer lays the two lines side by side when they fit (a
  /// `Wrap`) and each row takes only its own width; the card keeps them
  /// stacked, each row filling the column.
  final bool inline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastPerf = ref.watch(sessionLastPerformanceProvider(exerciseName));
    if (!lastPerf.hasData) return const SizedBox.shrink();

    final children = <Widget>[];

    final lastText = lastLineText(lastPerf);
    if (lastText != null) {
      children.add(Padding(
        key: const Key('exercise-last-line'),
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
          children: [
            const Icon(Icons.history, size: 10, color: AppColors.textDim),
            const SizedBox(width: 3),
            // Flexible + ellipsis: at 320 dp and a large font this line
            // overflowed (flip R4A-03).
            Flexible(
              child: Text(
                lastText,
                maxLines: lastMaxLines,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.textDim,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
      ));
    }

    // "Try: 52.5kg × 10": the load rule's answer, or nothing.
    final next = lastPerf.learnedTry;
    if (next != null && next.weight > 0 && showTry) {
      // Which way the kilos go, for a screen reader too: on an assisted lift
      // (OI-731) progress is less help.
      final (arrow, spoken) = switch (next.step) {
        NextLoadStep.hold => (Icons.arrow_forward, 'Same weight'),
        final step
            when (step == NextLoadStep.backOff) !=
                isAssistedLift(exerciseName) =>
          (Icons.arrow_downward, 'Weight down'),
        _ => (Icons.arrow_upward, 'Weight up'),
      };
      children.add(Padding(
        key: const Key('exercise-try-line'),
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Icon(arrow,
                size: 10, color: AppColors.accent, semanticLabel: spoken),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                'TRY: ${next.weight.toStringAsFixed(1)}KG × '
                '${tryRepsOf(next, fallbackReps)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.accent,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
      ));
    }

    if (inline) {
      return Wrap(spacing: 16, children: children);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
