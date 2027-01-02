part of 'screen.dart';

extension _DestructiveIntent on _AiCoachScreenState {

  // ────────────────────────────────────────────────────────────────
  // Phase A.11 — destructive tool intent tile (opens modal sheet)
  // ────────────────────────────────────────────────────────────────

  Widget _buildDestructiveIntentTile(BuildContext context, ToolIntent intent) {
    // b3d5f8: the line is a public widget (IntentTerminalPill) so its states,
    // including "Applied in part", are widget-tested.
    if (IntentTerminalPill.shows(intent.status)) {
      return IntentTerminalPill(intent: intent);
    }
    final ask = coachAskOf(intent.type);
    return CoachAskBubble(
      question: ask.question,
      yes: ask.yes,
      busy: intent.status == ToolIntentStatus.executing,
      onYes: () => _openIntentSheet(context, intent),
      onNo: () =>
          ref.read(pendingToolIntentsProvider.notifier).reject(intent.id),
      child: Text(
        intent.previewSummary.isNotEmpty
            ? intent.previewSummary
            : 'A change to your plan.',
        style: coachAskText,
      ),
    );
  }

  void _openIntentSheet(BuildContext context, ToolIntent intent) {
    final Widget diffPreview;
    switch (intent.type) {
      case 'swap_exercise':
        diffPreview = SwapExerciseDiff(intent: intent);
        break;
      case 'modify_workout_for_injury':
        diffPreview = InjuryModifyDiff(intent: intent);
        break;
      case 'reschedule_week':
        diffPreview = RescheduleWeekDiff(intent: intent);
        break;
      case 'generate_hotel_workout':
        diffPreview = HotelWorkoutDiff(intent: intent);
        break;
      case 'regenerate_plan_block':
        diffPreview = RegeneratePlanDiff(intent: intent);
        break;
      case 'switch_goal':
        diffPreview = SwitchGoalDiff(intent: intent);
        break;
      case 'create_custom_template':
        diffPreview = CustomTemplateDiff(intent: intent);
        break;
      case 'schedule_template':
        diffPreview = ScheduleTemplateDiff(intent: intent);
        break;
      default:
        diffPreview = const Text('Shall I make this change?');
    }
    ToolConfirmSheet.show(
      context,
      intent: intent,
      diffPreview: diffPreview,
    );
  }
}
