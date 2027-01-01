import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';

/// Puts the missed workout of [day] on [target]. True when it moved; the week's
/// question is then answered. Home's card and the coach both do it here.
Future<bool> moveMissedWorkout(
  WidgetRef ref, {
  required String day,
  required String target,
}) async {
  final store = MissedQuestionStore.instance;
  final result = await ref
      .read(daySwapControllerProvider)
      .swap(dateA: day, dateB: target, origin: DaySwapOrigin.missedCard);
  if (result is! DaySwapDone) return false;
  store.finish(day, MissedOutcome.moved);
  return true;
}
