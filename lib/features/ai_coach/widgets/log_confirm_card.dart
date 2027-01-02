import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../providers/ai_coach_provider.dart';
import '../services/coach_ask.dart';
import '../services/coach_meal_log.dart';
import '../services/conversational_log_handler.dart';
import 'coach_ask_bubble.dart';
import 'coach_meal_items_view.dart';

/// The coach's message about something the user said he ate, drank, weighed or
/// slept, at the end of the chat: what it would log, and "Aye ..." / "Not now".
/// Water, weight, sleep and measurement log by themselves after 5 seconds, and
/// say so. A FOOD card (OI-348 Landing 3b, founder P5)
/// shows one row per food and waits for the yes, with no countdown, for at
/// most an hour ([PendingLogAction.foodCardTtl]); the kill switch
/// `disable_coach_meal_items_card` restores the old 5 s food card.
class LogConfirmCard extends ConsumerStatefulWidget {
  final PendingLogAction action;

  const LogConfirmCard({super.key, required this.action});

  @override
  ConsumerState<LogConfirmCard> createState() => LogConfirmCardState();
}

/// Public for tests only (OI-348 Landing 3b reads [debugCountdown]).
@visibleForTesting
class LogConfirmCardState extends ConsumerState<LogConfirmCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _countdownController;
  bool _isExecuting = false;

  /// OI-348 Landing 3b: a food card with the meal card on has no countdown.
  /// Decided once per mount, so the switch flipping mid-card changes nothing.
  late final bool _waitsForTap;

  /// The countdown controller, for tests (`isAnimating` proves no timer).
  @visibleForTesting
  AnimationController get debugCountdown => _countdownController;

  @override
  void initState() {
    super.initState();
    _countdownController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
      // The seconds are a promise, not a movement: a phone set to "reduce
      // motion" would end them after a quarter of one.
      animationBehavior: AnimationBehavior.preserve,
    );
    _waitsForTap = widget.action.type == LogActionType.food &&
        coachMealItemsCardEnabled();
    // Auto-confirm after 5 seconds (never for a food card that waits for a tap)
    if (!_waitsForTap) {
      _countdownController.forward().whenComplete(_onAutoConfirm);
    }
  }

  @override
  void dispose() {
    _countdownController.dispose();
    super.dispose();
  }

  Future<void> _onAutoConfirm() async {
    if (mounted &&
        !widget.action.isLogged &&
        !widget.action.isDismissed &&
        !_isExecuting) {
      await _execute();
    }
  }

  Future<void> _execute() async {
    if (_isExecuting) return;
    // OI-348 Landing 3b: checked FIRST, before the save is claimed. A tap on
    // a food card past its hour (or a retry of a failed save past it) writes
    // nothing; a tap inside the hour runs to the end on createdAt's day.
    if (widget.action.isStaleFood(nowWall())) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        wardMessage('This suggestion has expired.', tone: WardMessageTone.bad),
      );
      _dismiss();
      return;
    }
    setState(() => _isExecuting = true);
    _countdownController.stop();

    // OI-493 Landing B (B6): captured BEFORE the await (a non-autoDispose
    // provider), so a card unmounted during its save still marks the action
    // logged (the shared action object: a remounted card's countdown stops)
    // and still clears it.
    final actions = ref.read(pendingLogActionsProvider.notifier);
    final handler = ConversationalLogHandler(ref);
    final success = await handler.executeAction(widget.action);

    if (success) {
      actions.markLogged(widget.action.id);
      if (!mounted) {
        actions.removeSettled();
        return;
      }
      // Brief "Logged ✓" state, then remove
      await Future.delayed(const Duration(milliseconds: 1500));
      if (mounted) {
        actions.removeSettled();
      }
    } else if (mounted) {
      setState(() => _isExecuting = false);
    }
  }

  void _dismiss() {
    _countdownController.stop();
    ref.read(pendingLogActionsProvider.notifier).dismiss(widget.action.id);
    ref.read(pendingLogActionsProvider.notifier).removeSettled();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    if (action.isLogged) {
      return CoachQuietLine(
        text: '${action.displayText} · logged',
        icon: Icons.check_circle,
        color: AppColors.ok,
      );
    }
    if (action.isDismissed) return const SizedBox.shrink();
    if (_waitsForTap) return _buildFoodCard();

    // It saves by itself, so it asks nothing: it says when.
    return AnimatedBuilder(
      animation: _countdownController,
      builder: (context, _) {
        final running = _countdownController.isAnimating;
        final left = (5 * (1 - _countdownController.value)).ceil();
        return CoachAskBubble(
          question: _isExecuting
              ? 'Logging it now.'
              : running
                  ? 'Logging this in $left s.'
                  : coachAskOf('log_set').question,
          yes: running || _isExecuting
              ? 'Aye, log it now'
              : coachAskOf('log_set').yes,
          busy: _isExecuting,
          onYes: _execute,
          onNo: _dismiss,
          child: Text(action.displayText, style: coachAskText),
        );
      },
    );
  }

  /// OI-348 Landing 3b: the food card waits for a yes and shows one row per
  /// food, the slot and the total `logMeal` will store.
  Widget _buildFoodCard() {
    final data = widget.action.data;
    // B-pass F1: an expired card keeps its no, so it can always be cleared
    // from the chat; only the yes goes.
    if (widget.action.isStaleFood(nowWall())) {
      return CoachBubbleFrame(
        key: const Key('coach_food_card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.action.displayText, style: coachAskText),
            const SizedBox(height: 8),
            Text(kCoachTooOldLine,
                style: coachAskText.copyWith(color: AppColors.textDim)),
            const SizedBox(height: 10),
            CoachAskButton(
              key: const Key('coach_food_card_skip'),
              label: kCoachNo,
              onTap: _dismiss,
            ),
          ],
        ),
      );
    }
    final items = coachItemsFromTag(data) ?? const [];
    final totals = NutritionWriteService.mealTotals(items);
    final slot =
        resolveCoachMealSlot(coachMealTypeOf(data), widget.action.createdAt);
    final ask = coachAskOf('log_meal_by_text');
    return CoachAskBubble(
      key: const Key('coach_food_card'),
      question: ask.question,
      yes: ask.yes,
      busy: _isExecuting,
      onYes: _execute,
      onNo: _dismiss,
      yesKey: const Key('coach_food_card_confirm'),
      noKey: const Key('coach_food_card_skip'),
      child: CoachMealItemsView(
        items: items,
        totalKcal: totals.kcal,
        totalProtein: totals.protein,
        slot: slot[0].toUpperCase() + slot.substring(1),
      ),
    );
  }
}
