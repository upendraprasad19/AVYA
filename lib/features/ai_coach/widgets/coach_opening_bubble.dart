import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/swap_service.dart'
    show ShortenDayException;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';
import 'package:icanbefitter/features/home/services/move_missed_workout.dart';
import 'package:icanbefitter/features/train/services/start_today_workout.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../models/tool_intent.dart';
import '../providers/coach_opening_provider.dart';
import '../providers/pending_tool_intents_provider.dart';
import '../services/coach_opening.dart';
import 'coach_ask_bubble.dart';

/// The coach speaks first: one line from the user's own plan and log, with the
/// next step under it. Not a message of the thread: nothing is stored while it
/// stands (`SendMessageNotifier` keeps it when the user answers in words).
class CoachOpeningBubble extends ConsumerStatefulWidget {
  const CoachOpeningBubble({
    super.key,
    required this.opening,
    required this.onAsk,
  });

  final CoachOpening opening;

  /// Sends a question, as a chip does.
  final ValueChanged<String> onAsk;

  @override
  ConsumerState<CoachOpeningBubble> createState() => _CoachOpeningBubbleState();
}

class _CoachOpeningBubbleState extends ConsumerState<CoachOpeningBubble> {
  CoachOpeningAction? _busy;

  Future<void> _do(CoachOpeningAction action) async {
    if (_busy != null) return;
    setState(() => _busy = action);
    try {
      switch (action) {
        case CoachOpeningAction.start:
          await startTodayWorkout(context, ref);
        case CoachOpeningAction.shorten:
          await _shorten();
        case CoachOpeningAction.carryOut:
          await _carryOut();
        case CoachOpeningAction.leave:
          leaveCoachOpening(ref);
        case CoachOpeningAction.logMeal:
          context.go('/nutrition');
        case CoachOpeningAction.askFood:
          widget.onAsk(action.words);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Asks the day first whether it can be that short, so nobody says Aye to a
  /// change that then fails; then the card the coach itself would make.
  Future<void> _shorten() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String words, {WardMessageTone tone = WardMessageTone.plain}) =>
        messenger.showSnackBar(wardMessage(words, tone: tone));
    final cards = ref.read(pendingToolIntentsProvider.notifier);
    final today = istTodayStr();
    try {
      final able = await ref
          .read(swapServiceProvider)
          .shortenDay(
            date: today,
            targetMinutes: kCoachShortMinutes,
            write: false,
          );
      if (able.droppedExerciseNames.isEmpty && !able.finisherDropped) {
        say('It takes about ${able.estimatedOriginalMinutes} minutes already.');
        return;
      }
    } on ShortenDayException catch (e) {
      final least = e.minutes;
      if (least == null) {
        unawaited(
          ErrorTelemetry.logEvent('coach_opening_shorten', message: e.code),
        );
      }
      say(
        least == null
            ? 'Could not make it shorter. Please try again.'
            : 'The main lifts alone need about $least minutes.',
        tone: least == null ? WardMessageTone.bad : WardMessageTone.plain,
      );
      return;
    }
    cards.addIntents([
      ToolIntent(
        id: 'sheet_shorten_${DateTime.now().millisecondsSinceEpoch}',
        type: 'shorten_workout',
        payload: {'minutes': kCoachShortMinutes, 'date': today},
        confirmationClass: ConfirmationClass.trivial,
        previewSummary: 'Shorten today to $kCoachShortMinutes minutes',
        createdAt: DateTime.now(),
      ),
    ]);
  }

  Future<void> _carryOut() async {
    final q = ref.read(missedQuestionProvider);
    final target = q?.target;
    if (q == null || target == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final moved = await moveMissedWorkout(ref, day: q.day, target: target);
    messenger.showSnackBar(
      wardMessage(
        moved
              ? MissedQuestionCopy.moved(q.workout, toToday: true)
              : MissedQuestionCopy.notMoved,
        tone: moved ? WardMessageTone.ok : WardMessageTone.bad,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asked = ref.watch(
      pendingToolIntentsProvider.select(
        (cards) => cards.any(
          (i) =>
              i.type == 'shorten_workout' &&
              (i.isActionable || i.status == ToolIntentStatus.executing),
        ),
      ),
    );
    final actions = [
      for (final a in widget.opening.actions)
        if (a != CoachOpeningAction.shorten || !asked) a,
    ];
    return CoachBubbleFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.opening.text, style: coachAskText),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in actions)
                  CoachAskButton(
                    label: a.words,
                    filled: a == actions.first,
                    busy: _busy == a,
                    onTap: _busy != null ? null : () => _do(a),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
