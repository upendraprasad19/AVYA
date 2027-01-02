import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';

import '../models/tool_intent.dart';
import '../services/coach_ask.dart';
import '../services/executed_message.dart';
import 'coach_ask_bubble.dart';

// The pill's lifetime lives with the intent model (the provider's sweep reads
// it too); re-exported so the widget's importers keep one import.
export '../models/tool_intent.dart' show kPartialPillVisibleFor;

/// The quiet line a coach question leaves once it is settled: what was done,
/// "Left as it was." or "Too old now. Ask me again.". One widget for every
/// typed card, destructive or not.
///
/// b3d5f8: an executed intent whose action left part of its offer undone
/// carries [ToolIntent.outcomeLabel] / [ToolIntent.outcomeNote]; the line then
/// reads `Applied in part: <what was left out>` in the warning colour. It is
/// the only standing record of a partial result.
class IntentTerminalPill extends StatelessWidget {
  const IntentTerminalPill({super.key, required this.intent});

  final ToolIntent intent;

  /// The statuses this line renders. Anything else is still a live question.
  static bool shows(ToolIntentStatus status) =>
      status == ToolIntentStatus.executed ||
      status == ToolIntentStatus.rejected ||
      status == ToolIntentStatus.expired;

  /// Whether [intent] is an executed action with something left out.
  static bool isPartial(ToolIntent intent) =>
      intent.status == ToolIntentStatus.executed && intent.outcomeNote != null;

  static String lineFor(ToolIntent intent) {
    switch (intent.status) {
      case ToolIntentStatus.rejected:
        return kCoachLeftLine;
      case ToolIntentStatus.expired:
        return kCoachTooOldLine;
      default:
        return isPartial(intent)
            ? '${intent.outcomeLabel ?? 'Applied in part'}: '
                '${intent.outcomeNote}'
            : intent.executedLine ?? executedMessageFor(intent, null);
    }
  }

  static Color colorFor(ToolIntent intent) {
    if (intent.status != ToolIntentStatus.executed) return AppColors.textDim;
    return isPartial(intent) ? AppColors.warn : AppColors.ok;
  }

  @override
  Widget build(BuildContext context) => CoachQuietLine(
        text: lineFor(intent),
        icon: intent.status != ToolIntentStatus.executed
            ? null
            : isPartial(intent)
                ? Icons.error_outline
                : Icons.check_circle,
        color: colorFor(intent),
      );
}
