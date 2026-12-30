import 'package:icanbefitter/core/services/swap_service.dart'
    show ShortenDayResult;
import 'package:icanbefitter/core/utils/injury_vocab.dart';

import '../models/tool_intent.dart';
import 'log_set_day.dart';
import 'tool_outcome.dart';

/// The line a coach card shows once its action ran, for [intent], with what
/// its execution reported in [resultData] (Unit 3C, OI-396: d79
/// `Workout shortened · finisher removed`, d77 `Workouts updated · Knee added
/// to your injuries`).
///
/// b3d5f8: a result that left part of its offer undone (`not_applied`, read by
/// `tool_outcome.dart`) reads `Plan regenerated in part · 2 of 5 changes had a
/// problem`; a result with nothing left out is today's text, byte for byte.
///
/// OI-538 Landing 3c: a list action that changed nothing at all (the
/// dispatcher's `nothing_changed` flag: no day written, no other state
/// changed, nothing left out) reads [kNothingChangedText], never its "done"
/// line. The same line is what the coach is told (`CoachActionLog`), so the
/// card and the coach cannot differ. Moved here from `tool_confirm_card.dart`
/// (which re-exports it) so a service can call it.
String executedMessageFor(ToolIntent intent, Object? resultData) {
  var base = _executedMessage(intent, resultData);
  final outcome = toolOutcomeOf(intent.type, resultData);
  if (outcome.hasGaps) base = partialLine(intent.type, base, outcome);
  if (isNothingChanged(resultData)) base = kNothingChangedText;
  if (intent.type == 'modify_workout_for_injury' && resultData is Map) {
    final swaps = resultData['swaps'];
    if (swaps is List && swaps.isEmpty) base = 'No workouts changed';
  }
  if (intent.type == 'shorten_workout' && resultData is ShortenDayResult && resultData.finisherDropped) {
    return '$base · finisher removed';
  }
  if (intent.type == 'modify_workout_for_injury' && resultData is Map) {
    final token = resultData['profile_injury_added'];
    if (token is String && token.isNotEmpty) {
      return '$base · ${InjuryVocab.chipLabel(token)} added to your injuries';
    }
  }
  return base;
}

String _executedMessage(ToolIntent intent, Object? resultData) {
  switch (intent.type) {
    case 'swap_exercise':
      return 'Swapped';
    case 'log_set':
      return logSetDoneLine(resultData);
    case 'shorten_workout':
      return 'Workout shortened';
    case 'create_custom_exercise':
      return 'Created';
    case 'modify_workout_for_injury':
      return 'Workouts updated';
    case 'reschedule_week':
      return 'Week reshuffled';
    case 'swap_workout_days':
      return 'Days swapped';
    case 'generate_hotel_workout':
      return 'Hotel plan generated';
    case 'regenerate_plan_block':
      return 'Plan regenerated';
    case 'switch_goal':
      return 'Goal switched';
    case 'create_custom_template':
      return 'Template saved';
    case 'schedule_template':
      return 'Template scheduled';
    case 'log_meal_by_text':
      return 'Logged';
    default:
      return 'Done';
  }
}
