import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../models/tool_intent.dart';

// The pill's lifetime lives with the intent model (the provider's sweep reads
// it too); re-exported so the widget's importers keep one import.
export '../models/tool_intent.dart' show kPartialPillVisibleFor;

/// The small pill a destructive coach intent collapses to once it is settled:
/// `Applied: <preview>`, `Dismissed: <preview>`, `Expired: <preview>`.
///
/// b3d5f8: an executed intent whose action left part of its offer undone
/// carries [ToolIntent.outcomeLabel] / [ToolIntent.outcomeNote]; the pill then
/// reads `Applied in part: <what was left out>` in the warning colour, on up
/// to two lines. It is the only standing record of a partial result (the six
/// list-applying coach tools are all destructive and never render the inline
/// card).
class IntentTerminalPill extends StatelessWidget {
  const IntentTerminalPill({super.key, required this.intent});

  final ToolIntent intent;

  /// The statuses this pill renders. Anything else is still a live tile.
  static bool shows(ToolIntentStatus status) =>
      status == ToolIntentStatus.executed ||
      status == ToolIntentStatus.rejected ||
      status == ToolIntentStatus.expired;

  /// Whether [intent] is an executed action with something left out.
  static bool isPartial(ToolIntent intent) =>
      intent.status == ToolIntentStatus.executed && intent.outcomeNote != null;

  /// The pill's label.
  static String labelFor(ToolIntent intent) {
    switch (intent.status) {
      case ToolIntentStatus.rejected:
        return 'Dismissed';
      case ToolIntentStatus.expired:
        return 'Expired';
      default:
        return isPartial(intent)
            ? (intent.outcomeLabel ?? 'Applied in part')
            : 'Applied';
    }
  }

  /// The text after the label: what was left out, or the preview summary.
  static String textFor(ToolIntent intent) =>
      isPartial(intent) ? intent.outcomeNote! : intent.previewSummary;

  /// The pill's colour.
  static Color colorFor(ToolIntent intent) {
    if (intent.status != ToolIntentStatus.executed) return AppColors.textDim;
    return isPartial(intent) ? AppColors.warn : AppColors.ok;
  }

  static IconData _iconFor(ToolIntent intent) {
    switch (intent.status) {
      case ToolIntentStatus.rejected:
        return Icons.cancel_outlined;
      case ToolIntentStatus.expired:
        return Icons.schedule;
      default:
        return isPartial(intent) ? Icons.error_outline : Icons.check_circle;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(intent);
    final partial = isPartial(intent);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
            color.withValues(alpha: 0.08), AppColors.card),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment:
            partial ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Icon(_iconFor(intent), color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${labelFor(intent)}: ${textFor(intent)}',
              maxLines: partial ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySm.copyWith(
                  fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
