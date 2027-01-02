// Home for somebody who missed two or more workouts in a row (plan
// docs/plans/2026-12-30-welcome-back.md).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/missed_question_copy.dart';
import 'package:icanbefitter/core/copy/welcome_back_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/welcome_back_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/welcome_back_provider.dart';
import '../services/missed_question.dart';
import '../services/rest_day_line.dart';
import 'home_question_box.dart';

/// Nothing while there is nobody to greet. [onStart] is Home's own way to start
/// today's workout.
class WelcomeBackCard extends ConsumerStatefulWidget {
  const WelcomeBackCard({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  ConsumerState<WelcomeBackCard> createState() => _WelcomeBackCardState();
}

class _WelcomeBackCardState extends ConsumerState<WelcomeBackCard> {
  /// The missed day asked about: "Do Pull today?".
  String? _sure;
  bool _busy = false;

  WelcomeBackStore get _store => WelcomeBackStore.instance;

  @override
  Widget build(BuildContext context) {
    final w = ref.watch(welcomeBackProvider);
    if (w == null) return const SizedBox.shrink();
    final move = w.move;
    final today = w.today;
    final asking = move != null && today != null && _sure == move.day;
    return HomeQuestionBox(
      key: const ValueKey('welcome-back'),
      eyebrow: WelcomeBackCopy.eyebrow,
      closeKey: const ValueKey('welcome-back-close'),
      onClose: _busy ? null : _store.putAway,
      title: asking
          ? WelcomeBackCopy.sure(move.workout)
          : WelcomeBackCopy.title(
              firstNameOf(ref.watch(userProfileProvider))),
      children: asking
          ? [
              _line(WelcomeBackCopy.leftOut(today)),
              _button(WelcomeBackCopy.doIt(move.workout), () => _move(move)),
              _button(WelcomeBackCopy.keep(today),
                  () => setState(() => _sure = null),
                  variant: WardButtonVariant.ghost),
            ]
          : _greeting(w),
    );
  }

  List<Widget> _greeting(WelcomeBack w) {
    final today = w.today;
    final next = w.next;
    final move = w.move;
    final ask = w.ask;
    return [
      _line(today != null
          ? WelcomeBackCopy.today(today)
          : WelcomeBackCopy.restDay(next?.name,
              next == null ? null : whenWords(istMidnight(nowWall()), next.date))),
      if (w.streakOver) _line(WelcomeBackCopy.streak(restDay: today == null)),
      if (today != null)
        _button(WelcomeBackCopy.start, () {
          // A second tap in the same frame.
          if (_store.doneOn == istTodayStr()) return;
          _store.putAway();
          widget.onStart();
        }),
      if (move != null)
        _button(
            WelcomeBackCopy.move(
                MissedQuestionCopy.weekday(DaySwapRules.utcDate(move.day)),
                move.workout,
                restDay: today == null),
            () => today == null
                ? _move(move)
                : setState(() => _sure = move.day),
            variant: WardButtonVariant.ghost),
      if (ask != null)
        _button(WelcomeBackCopy.why, () {
          MissedQuestionStore.instance.takeWeek(ask);
          _store.putAway(ask: ask);
        }, variant: WardButtonVariant.ghost),
    ];
  }

  Widget _line(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text,
            style: AppTypography.body.copyWith(color: AppColors.textDim)),
      );

  Widget _button(String label, VoidCallback onTap,
          {WardButtonVariant variant = WardButtonVariant.primary}) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: WardButton(
            label: label, variant: variant, onPressed: _busy ? null : onTap),
      );

  Future<void> _move(({String day, String workout}) move) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final result = await ref.read(daySwapControllerProvider).swap(
        dateA: move.day,
        dateB: istTodayStr(),
        origin: DaySwapOrigin.welcomeBack);
    final done = result is DaySwapDone;
    // The past day still reads as missed: only this puts the card away.
    if (done) _store.putAway();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(wardMessage(
        done
              ? MissedQuestionCopy.moved(move.workout, toToday: true)
              : MissedQuestionCopy.notMoved,
        tone: done ? WardMessageTone.ok : WardMessageTone.bad,
      ));
    if (mounted) {
      setState(() {
        _busy = false;
        _sure = null;
      });
    }
  }
}
