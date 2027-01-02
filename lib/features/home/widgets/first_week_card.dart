// A new account's first week on Home (first month 4): the list, and the
// questions of the first visit, one sheet at a time.

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/first_week_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/profile/services/workout_time_save.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:intl/intl.dart';

import '../providers/first_week_provider.dart';
import '../services/first_week.dart';
import '../services/rest_day_line.dart';
import 'first_week_sheets.dart';

class FirstWeekCard extends ConsumerStatefulWidget {
  const FirstWeekCard({super.key});

  @override
  ConsumerState<FirstWeekCard> createState() => _FirstWeekCardState();
}

class _FirstWeekCardState extends ConsumerState<FirstWeekCard> {
  late final AppLifecycleListener _lifecycle;
  bool _asking = false;

  FirstWeekStore get _store => FirstWeekStore.instance;

  @override
  void initState() {
    super.initState();
    // Notifications may have been allowed in the phone's settings.
    _lifecycle = AppLifecycleListener(onResume: () {
      if (mounted) ref.invalidate(firstWeekProvider);
    });
    _store.revision.addListener(_mayNotify);
    _mayNotify();
  }

  @override
  void dispose() {
    _store.revision.removeListener(_mayNotify);
    _lifecycle.dispose();
    super.dispose();
  }

  /// For whoever signed in after the splash screen.
  void _mayNotify() {
    if (kIsWeb || _asking || !_store.takeNotifyAsk(signedUp: true)) return;
    unawaited(askToNotify());
  }

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(firstWeekProvider);
    // Built again when Home is on top (again), so an open question is not lost
    // under another sheet or tab.
    final onTop = (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.of(context);
    if (week == null) return const SizedBox.shrink();
    if (week.marks.isNotEmpty || (week.ask != null && onTop && !_asking)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
    }
    final list = week.list;
    return list == null ? const SizedBox.shrink() : _list(week, list);
  }

  void _settle() {
    if (!mounted) return;
    final week = ref.read(firstWeekProvider);
    if (week == null) return;
    _store.mark(week.marks);
    final ask = week.ask;
    if (ask == null || _asking) return;
    if (ModalRoute.of(context)?.isCurrent == false ||
        !TickerMode.of(context) ||
        // Something stands over the tabs.
        Navigator.of(context, rootNavigator: true).canPop()) {
      return;
    }
    unawaited(switch (ask) {
      FirstWeekAsk.startToday => _askStart(week),
      FirstWeekAsk.time => _askTime(week),
    });
  }

  String _first(FirstWeek week) {
    final today = istMidnight(nowWall());
    final day = DaySwapRules.utcDate(week.workoutDay!);
    return FirstWeekCopy.firstIs(
        week.workout!,
        week.workoutDay == istTodayStr()
            ? 'today'
            : whenWords(today, DateTime(day.year, day.month, day.day)));
  }

  String _weekday(String day) =>
      DateFormat('EEEE').format(DaySwapRules.utcDate(day));

  Future<void> _askStart(FirstWeek week) async {
    _asking = true;
    final messenger = ScaffoldMessenger.of(context);
    final swaps = ref.read(daySwapControllerProvider);
    final today = istTodayStr();
    final day = week.workoutDay!;
    try {
      final start = await askStartToday(context,
          first: _first(week), day: _weekday(day));
      if (start == true) {
        final moved = await swaps.swap(
            dateA: day, dateB: today, origin: DaySwapOrigin.firstDay);
        if (moved is! DaySwapDone) {
          _say(messenger, FirstWeekCopy.notMoved(_weekday(day)), tone: WardMessageTone.bad);
        }
      }
    } finally {
      _asking = false;
      // Answered or closed: Home goes on with the time.
      _store.mark([FirstWeekMark.restAsked]);
      if (mounted) setState(() {});
    }
  }

  Future<void> _askTime(FirstWeek week) async {
    if (_asking) return;
    _asking = true;
    final messenger = ScaffoldMessenger.of(context);
    // Kept past Home: the person may leave while it is being saved.
    final providers = ProviderScope.containerOf(context, listen: false);
    try {
      final time = await askWorkoutTime(context,
          first: week.list?.workout == true || week.workoutDay == null
              ? null
              : _first(week));
      _store.mark([FirstWeekMark.timeAsked]);
      _store.leaveNotifyAsk();
      if (time == null) return;
      if (!await saveWorkoutTime(providers, time)) {
        _say(messenger, FirstWeekCopy.notSaved, tone: WardMessageTone.bad);
        return;
      }
      // Now, and not before the person knows what for.
      if (!kIsWeb && !notificationsAllowed()) await askToNotify();
      _store.mark([
        FirstWeekMark.timeSet,
        if (!kIsWeb && notificationsAllowed()) FirstWeekMark.pushOn,
      ]);
      final at = workoutReminderReaching(providers.read(userProfileProvider));
      final clock = clockWords(time);
      _say(
          messenger,
          at != null
              ? FirstWeekCopy.reminded(clockWords(clockOfMinute(at)))
              : kIsWeb || notificationsAllowed()
                  ? FirstWeekCopy.saved(clock)
                  : FirstWeekCopy.shown(clock),
          tone: WardMessageTone.ok);
    } finally {
      _asking = false;
      if (mounted) setState(() {});
    }
  }

  void _say(ScaffoldMessengerState messenger, String text,
          {WardMessageTone tone = WardMessageTone.plain}) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(wardMessage(text, tone: tone));

  Widget _list(FirstWeek week, FirstWeekList list) {
    final day = week.workoutDay;
    final rows = <(String, bool, VoidCallback)>[
      (FirstWeekCopy.planMade, true, () {}),
      (FirstWeekCopy.setTime, list.time, () => unawaited(_askTime(week))),
      (
        day == null || day == istTodayStr()
            ? FirstWeekCopy.firstWorkout
            : '${FirstWeekCopy.firstWorkout}, ${_weekday(day)}',
        list.workout,
        () => context.go('/train')
      ),
      (FirstWeekCopy.logMeal, list.meal, () => context.go('/nutrition')),
      (FirstWeekCopy.askCoach, list.coach, () => context.go('/ai-coach')),
    ];
    final done = rows.where((r) => r.$2).length;
    // The workout is the main one; then whatever is open.
    final main = !list.workout ? 2 : rows.indexWhere((r) => !r.$2);
    return Container(
      key: const ValueKey('first-week'),
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(FirstWeekCopy.eyebrow,
                  style: AppTypography.mono
                      .copyWith(color: AppColors.accent, letterSpacing: 2)),
              Text(
                  done == rows.length
                      ? FirstWeekCopy.allDone
                      : '$done OF ${rows.length}',
                  style: AppTypography.mono.copyWith(color: AppColors.textDim)),
            ],
          ),
          const SizedBox(height: 6),
          for (final (i, (label, isDone, open)) in rows.indexed)
            _row(label, isDone, i == main, open),
        ],
      ),
    );
  }

  Widget _row(String label, bool done, bool main, VoidCallback open) =>
      Semantics(
        button: !done,
        checked: done,
        child: InkWell(
          onTap: done ? null : open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Icon(done ? Icons.check_circle : Icons.circle_outlined,
                    size: 18, color: done ? AppColors.ok : AppColors.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.body.copyWith(
                      color: done ? AppColors.textDim : AppColors.textPrimary,
                      fontWeight: main ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                if (main)
                  const Icon(Icons.arrow_forward,
                      size: 17, color: AppColors.accent),
              ],
            ),
          ),
        ),
      );
}
