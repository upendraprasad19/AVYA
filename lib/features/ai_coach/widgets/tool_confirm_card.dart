export '../services/executed_message.dart' show executedMessageFor;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/services/day_swap/day_swap_copy.dart';
import '../../../core/services/day_swap/day_swap_result.dart';
import '../../../core/services/day_swap/day_swap_rules.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/nutrition_write_service.dart';
import '../../../core/services/swap_service.dart'
    show SwapService;
import '../../../core/theme/colors.dart';
import '../../../core/utils/cardio_format.dart'
    show formatExactDistance, formatExactDuration;
import '../../../core/utils/ist_date.dart' show utcDateOfIstDateStr;
import '../../../core/utils/weight_text.dart' show formatWeightDisplayValue;
import '../models/tool_intent.dart';
import '../providers/pending_tool_intents_provider.dart';
import '../services/coach_exercise_name.dart';
import '../services/coach_meal_log.dart';
import '../services/coach_ask.dart';
import '../services/log_set_day.dart';
import 'coach_ask_bubble.dart';
import 'coach_meal_items_view.dart';
import 'diff_preview/swap_target_label.dart';
import 'intent_terminal_pill.dart';
import '../../train/providers/day_swap_provider.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/exercise_words.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// A question of the coach in the chat, for a typed tool intent: what it would
/// do, and "Aye ..." / "Not now". Both the `trivial` and the `reviewable` class
/// wait for the tap. `destructive` intents show the whole change first, in
/// [ToolConfirmSheet]. Once answered it is one quiet line
/// ([IntentTerminalPill]).
class ToolConfirmCard extends ConsumerStatefulWidget {
  final ToolIntent intent;

  const ToolConfirmCard({super.key, required this.intent});

  @override
  ConsumerState<ToolConfirmCard> createState() => _ToolConfirmCardState();
}

class _ToolConfirmCardState extends ConsumerState<ToolConfirmCard> {
  // B-4 (APK Test #6): auto-confirm timer removed. Spec §5.3 requires
  // explicit Apply/Dismiss on every confirmation class — no tap-anywhere,
  // no countdown auto-fire.
  bool _executing = false;

  @override
  void initState() {
    super.initState();
  }

  Future<void> _confirm() async {
    if (!mounted || _executing) return;
    setState(() => _executing = true);
    final result = await ref
        .read(pendingToolIntentsProvider.notifier)
        .confirm(widget.intent.id);
    if (!mounted) return;
    setState(() => _executing = false);
    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        wardMessage(result.errorMessage ?? 'Failed', tone: WardMessageTone.bad),
      );
    }
  }

  void _skip() =>
      ref.read(pendingToolIntentsProvider.notifier).reject(widget.intent.id);

  Future<void> _retry() async {
    if (_executing) return;
    setState(() => _executing = true);
    final result = await ref
        .read(pendingToolIntentsProvider.notifier)
        .retry(widget.intent.id);
    if (!mounted) return;
    setState(() => _executing = false);
    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        wardMessage(result.errorMessage ?? 'Failed', tone: WardMessageTone.bad),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final intent = widget.intent;

    if (IntentTerminalPill.shows(intent.status)) {
      return IntentTerminalPill(intent: intent);
    }
    if (intent.status == ToolIntentStatus.failed) return _buildFailedState();

    // pending | confirming | executing. B-4: both classes wait for a tap.
    final ask = coachAskOf(intent.type);
    return CoachAskBubble(
      question: ask.question,
      yes: ask.yes,
      busy: _executing,
      onYes: _confirm,
      onNo: _skip,
      child: intent.type == 'log_meal_by_text' && coachMealItemsCardEnabled()
          ? _buildMealItems(intent)
          : Text(_buildSummary(intent), style: coachAskText),
    );
  }

  Widget _buildFailedState() => CoachBubbleFrame(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.error_outline,
                      color: AppColors.bad, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.intent.errorMessage ?? 'Failed',
                      style: coachAskText),
                ),
              ],
            ),
            const SizedBox(height: 10),
            CoachAskButton(
              label: 'Retry',
              busy: _executing,
              onTap: _executing ? null : _retry,
            ),
          ],
        ),
      );

  /// OI-348 Landing 3b (founder P5): the meal card shows each parsed food and
  /// the total the dispatcher will store (the same override parse and the
  /// same `logMeal` rule), not one line of totals.
  Widget _buildMealItems(ToolIntent intent) {
    final p = intent.payload;
    final overrides = coachToolOverrides(p);
    final items = coachItemsFromParsedMeal(p);
    final totals = NutritionWriteService.mealTotals(items,
        overrideCals: overrides.cals, overrideProtein: overrides.protein);
    final slot = resolveCoachMealSlot(coachMealTypeOf(p), intent.createdAt);
    return CoachMealItemsView(
      items: items,
      totalKcal: totals.kcal,
      totalProtein: totals.protein,
      slot: slot[0].toUpperCase() + slot.substring(1),
      showGrams: false,
      lowConfidence: p['confidence']?.toString() == 'low',
    );
  }

  String _buildSummary(ToolIntent intent) {
    if (intent.type == 'swap_exercise') {
      final fromId = intent.payload['exerciseId']?.toString() ?? '';
      final toId = intent.payload['newExerciseId']?.toString() ?? '';
      final fromName = _resolveExerciseName(fromId) ?? fromId;
      // The row the swap writes, so APPLY approves what lands in the workout;
      // when the write would refuse, the card says so before APPLY (OI-538
      // 3d-ii: the coach sends names, and an unknown one is not swapped).
      final target = SwapService.targetRow(HiveService.instance, toId);
      final toName = swapTargetLabel(target, toId);
      final reason = intent.payload['reason']?.toString();
      final base = '$fromName \u2192 $toName';
      return reason != null && reason.isNotEmpty ? '$base\n$reason' : base;
    }
    if (intent.type == 'log_set') {
      final exerciseId = intent.payload['exerciseId']?.toString() ?? '';
      final day = intent.payload['date']?.toString() ?? '';
      final name = _names.putIfAbsent(
          '$day $exerciseId',
          () => coachLogExercise(exerciseId, day: utcDateOfIstDateStr(day))
              .name)!;
      final note = logSetDayNote(name, intent.payload);
      return [logSetCardSummary(name, intent.payload), ?note].join('\n');
    }
    if (intent.type == 'shorten_workout') {
      final minutes = intent.payload['minutes'];
      final date = intent.payload['date'] as String?;
      return date != null
          ? 'Shorten $date workout to $minutes min'
          : "Shorten today's workout to $minutes min";
    }
    if (intent.type == 'swap_workout_days') {
      return _buildSwapWorkoutDaysSummary(intent);
    }
    if (intent.type == 'create_custom_exercise') {
      final name = intent.payload['name']?.toString() ?? '';
      return '$name\n${newExerciseWords(intent.payload)}';
    }
    if (intent.type == 'log_meal_by_text') {
      final foodName = intent.payload['food_name']?.toString() ?? 'Meal';
      final cal = intent.payload['total_calories'] ?? 0;
      final protein = intent.payload['total_protein_g'] ?? 0;
      final confidence = intent.payload['confidence']?.toString();
      final base = '$foodName \u2014 $cal kcal \u00b7 ${protein}g protein';
      if (confidence == 'low') {
        return '$base\n(low confidence \u2014 review carefully)';
      }
      return base;
    }
    return intent.previewSummary;
  }

  /// The card is a PREVIEW built from LIVE state (design decision 2): the
  /// engine re-checks everything at APPLY (spec §5.1), so a lock or the
  /// allowance shown here can go stale between the coach's suggestion and
  /// the tap — the resulting failure surfaces via the normal
  /// ToolExecutionResult.failure snackbar path, same as every other tool.
  String _buildSwapWorkoutDaysSummary(ToolIntent intent) {
    final dateA = intent.payload['dateA']?.toString();
    final dateB = intent.payload['dateB']?.toString();
    if (dateA == null || dateB == null) return intent.previewSummary;
    final weekStart = DaySwapRules.mondayOf(dateA);
    final week = ref.read(daySwapWeekProvider(weekStart));
    DaySwapDayState stateOf(String d) => week.firstWhere(
          (s) => s.date == d,
          orElse: () => DaySwapDayState(
              date: d,
              row: null,
              lock: DaySwapRefusal.noRow,
              isMoved: false,
              title: ''),
        );
    final a = stateOf(dateA);
    final b = stateOf(dateB);
    final preview =
        ref.read(daySwapControllerProvider).preview(dateA, dateB,
            origin: DaySwapOrigin.coach);
    final lines = <String>[
      DaySwapCopy.coachCardTitle(dateA, dateB),
      DaySwapCopy.coachCardMove(title: a.title, from: dateA, to: dateB),
      DaySwapCopy.coachCardMove(title: b.title, from: dateB, to: dateA),
      DaySwapCopy.coachCardAllowance(preview.allowance,
          currentWeekStart: weekStart),
    ];
    if (preview.warning != null) {
      lines.add(DaySwapCopy.restRunWarningLine(preview.warning!));
    }
    return lines.join('\n');
  }

  /// A name is looked up over every exercise: once, not in each build.
  final Map<String, String?> _names = {};
  String? _resolveExerciseName(String id) =>
      _names.putIfAbsent(id, () => coachExerciseNameForId(id));
}

/// The line a `log_set` card shows, built from the PAYLOAD the dispatcher
/// will write (OI-693: the card must show the minutes and the distance it is
/// about to save, not "0kg x 0"). A weight with its reps prints the line it
/// always printed; otherwise only the parts above 0: kg, reps, the time to the
/// second, the distance as it is stored (a 40 m carry read "0.0 km" until
/// OI-697), then the set count. Nothing that can be typed is rounded.
String logSetCardSummary(String name, Map<String, dynamic> payload) {
  final w = payload['weightKg'];
  final reps = payload['reps'];
  final sets = payload['sets'];
  final durationSec = (payload['durationSeconds'] as num?)?.toInt() ?? 0;
  final distanceKm = (payload['distanceKm'] as num?)?.toDouble() ?? 0;
  final hasWeight = w is num && w > 0;
  // The app's own sheet sends a double: "60kg", not "60.0kg".
  final kg = w is double ? formatWeightDisplayValue(w) : w;
  final hasReps = reps is num && reps > 0;
  if (durationSec <= 0 && distanceKm <= 0 && (hasWeight || !hasReps)) {
    return '$name \u2014 ${kg}kg \u00d7 $reps \u00d7 ${countLabel(sets, 'set')}';
  }
  final parts = <String>[
    if (hasWeight) '${kg}kg',
    if (hasReps) countLabel(reps, 'rep'),
    if (durationSec > 0) formatExactDuration(durationSec),
    if (distanceKm > 0) formatExactDistance(distanceKm),
  ];
  return '$name \u2014 ${parts.join(' \u00b7 ')} \u00d7 ${countLabel(sets, 'set')}';
}
