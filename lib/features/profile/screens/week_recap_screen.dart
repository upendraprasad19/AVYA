// The Sunday recap of a free user (first month 5): how the week went and one
// thing for the next.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/copy/week_recap_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/services/finish_moments.dart';
import 'package:icanbefitter/features/train/widgets/rank_streak_row.dart';
import 'package:icanbefitter/shared/widgets/empty_state.dart';
import 'package:icanbefitter/shared/widgets/error_state.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/profile_provider.dart';
import '../providers/week_recap_provider.dart';
import '../services/week_recap.dart';
import '../services/workout_reminder_reach.dart';
import '../widgets/weekly_aim_pips.dart';

class WeekRecapScreen extends ConsumerStatefulWidget {
  const WeekRecapScreen({super.key});

  @override
  ConsumerState<WeekRecapScreen> createState() => _WeekRecapScreenState();
}

class _WeekRecapScreenState extends ConsumerState<WeekRecapScreen> {
  /// "Not this week" was said. Not kept: the next visit asks again.
  bool _notNow = false;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    unawaited(WeeklyAimStore.instance.lookAgain());
  }

  void _back() => context.canPop() ? context.pop() : context.go('/profile');

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(child: _body()),
      );

  Widget _body() {
    final WeekRecap? recap;
    try {
      recap = ref.watch(weekRecapProvider);
    } catch (e, st) {
      if (!_reported) {
        _reported = true;
        unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'week_recap'));
      }
      return _page(null, [
        ErrorState(
          title: WeekRecapCopy.loadFailed,
          subtitle: 'Tap to retry',
          onRetry: () => ref.invalidate(weekRecapProvider),
        ),
      ]);
    }
    if (!ref.watch(hasWeekRecapProvider)) {
      // PRO since the message came, or switched off.
      return _page(null, [
        EmptyState(
          icon: Icons.calendar_today,
          title: WeekRecapCopy.noneTitle,
          subtitle: WeekRecapCopy.noneText,
          ctaLabel: WeekRecapCopy.openReports,
          onCta: () => openReports(GoRouter.of(context)),
        ),
      ]);
    }
    if (recap == null || isEmptyWeek(recap.week)) {
      return _page(null, const [
        EmptyState(
          icon: Icons.calendar_today,
          title: WeekRecapCopy.emptyTitle,
          subtitle: WeekRecapCopy.emptyText,
        ),
      ]);
    }
    return _page(recap, _content(recap));
  }

  Widget _page(WeekRecap? recap, List<Widget> content) {
    final result = recap?.result;
    final headline = recap == null
        ? null
        : result != null
            ? resultHeadline(result, running: recap.running)
            : recapHeadline(recap.week,
                first: recap.first,
                openToday: recap.running && recap.openToday);
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.sectionGap),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back, color: AppColors.accent),
                onPressed: _back,
              ),
              Expanded(
                child: Center(
                  child: switch (recap?.seal) {
                    final seal? =>
                      WardSealBadge(label: WeekRecapCopy.seal, subline: seal),
                    _ => null,
                  },
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ),
        if (headline != null)
          WardDispatchHeader(
            eyebrow: WeekRecapCopy.eyebrow,
            title: headline.text,
            emphasis: headline.gold,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content,
          ),
        ),
      ],
    );
  }

  List<Widget> _content(WeekRecap recap) {
    final quiet = recap.week.done == 0;
    final rank = ref.watch(finishRankProvider);
    return [
      if (recap.result case final result?) ...[
        _resultCard(result),
        const SizedBox(height: 18),
      ],
      Opacity(opacity: quiet ? 0.6 : 1, child: _strip(recap.week.days)),
      const SizedBox(height: 22),
      _tiles(recap),
      const SizedBox(height: 18),
      const Divider(height: 1, color: AppColors.line2),
      const SizedBox(height: 18),
      if (rank != null)
        RankStreakRow(rank,
            line: recap.everTrained ? null : WeekRecapCopy.noRankYet)
      else if (!recap.everTrained)
        Text(WeekRecapCopy.noRankYet,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: AppColors.textDim)),
      if (recap.taken case final aim?)
        _taken(recap, aim, rank)
      else if (recap.offer case final aim?)
        if (_notNow)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(WeekRecapCopy.noAim,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: AppColors.textDim)),
          )
        else
          _offer(recap, aim, rank),
    ];
  }

  // ── The week ───────────────────────────────────────────────────

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  Widget _strip(List<StripDay> days) => Row(
        children: [
          for (final (i, d) in days.indexed)
            Expanded(child: _day(_letters[i], d)),
        ],
      );

  /// No day is red here: a workout that was missed looks like any other day
  /// without one.
  Widget _day(String letter, StripDay d) {
    final done = d.status == CalendarDayStatus.completed;
    final sick = !done && d.row?['reason'] == kSickReason;
    final open = !done && !sick && isStripTrainingDay(d.status);
    return Semantics(
      label: '${weekdayOf(dayKeyOf(d.date))}, '
          '${done ? 'done' : sick ? 'sick day' : open ? 'not done' : DaySwapCopy.isJoinedLater(d.row) ? 'joined later' : 'rest'}',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        decoration: BoxDecoration(
          color: done ? AppColors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(
              color: done
                  ? AppColors.accent.withValues(alpha: 0.33)
                  : AppColors.line2),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Text(letter,
                  style:
                      AppTypography.monoXs.copyWith(color: AppColors.textDim)),
              const SizedBox(height: 2),
              Text('${d.date.day}',
                  style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.w800,
                      color: done ? AppColors.textPrimary : AppColors.textDim)),
              const SizedBox(height: 4),
              SizedBox(
                height: 13,
                child: done
                    ? const Icon(Icons.check,
                        size: 12, color: AppColors.accent)
                    : open
                        ? const Icon(Icons.fitness_center,
                            size: 10, color: AppColors.textDim)
                        : Text(sick ? 'S' : '—',
                            style: AppTypography.monoXs
                                .copyWith(color: AppColors.textDim)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tiles(WeekRecap recap) {
    final week = recap.week;
    final note = recap.running ? WeekRecapCopy.daysSoFar : WeekRecapCopy.days;
    final best = recap.best;
    final tiles = <Widget>[
      if (week.done > 0 && best != null)
        _tile(best.value, best.label, best.note),
      _tile('${week.meals}/7', WeekRecapCopy.meals, note),
      if (week.done == 0 && week.planned > 0) ...[
        _tile(
            '${week.planned}', WeekRecapCopy.workouts, WeekRecapCopy.waiting),
        _tile('1', WeekRecapCopy.toRestart, WeekRecapCopy.workout),
      ] else if (week.protein case final protein?)
        _tile('$protein/7', WeekRecapCopy.protein, note),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final t in tiles) Expanded(child: t)],
    );
  }

  Widget _tile(String value, String label, String note) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          children: [
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value,
                    style: AppTypography.h2.copyWith(fontSize: 26))),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  style: AppTypography.mono
                      .copyWith(color: AppColors.accent, letterSpacing: 1.5)),
            ),
            const SizedBox(height: 4),
            Text(note,
                textAlign: TextAlign.center,
                style:
                    AppTypography.bodySm.copyWith(color: AppColors.textDim)),
          ],
        ),
      );

  // ── The aim ────────────────────────────────────────────────────

  Widget _resultCard(AimResult r) => WardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r.met ? WeekRecapCopy.met : WeekRecapCopy.lastAim,
                style: AppTypography.mono.copyWith(
                    color: r.met ? AppColors.ok : AppColors.textDim,
                    letterSpacing: 2)),
            const SizedBox(height: 6),
            WardTwoEnds(
              start: Text(aimTitle(r.aim), style: AppTypography.h3),
              end: Text('${r.have}/${r.aim.goal}',
                  style: AppTypography.h3.copyWith(
                      color: r.met ? AppColors.ok : AppColors.textDim)),
            ),
            const SizedBox(height: 10),
            WeeklyAimPips(have: r.have, goal: r.aim.goal),
          ],
        ),
      );

  /// Set when the workout of [aim] is all that is missing for the next rank.
  String? _rankAfter(WeeklyAim aim, FinishRankRow? rank) =>
      aim.kind == AimKind.workout && rank != null && isOneDayAway(rank)
          ? rank.title
          : null;

  Widget _offer(WeekRecap recap, WeeklyAim aim, FinishRankRow? rank) {
    final restart = aim.kind == AimKind.restart;
    final rankName = _rankAfter(aim, rank);
    final clock =
        clockOf(ref.watch(userProfileProvider)['preferred_workout_time']);
    return _aimCard(
      eyebrow: recap.running ? WeekRecapCopy.nextWeek : WeekRecapCopy.thisWeek,
      title: restart
          ? WeekRecapCopy.restartAim(weekdayOf(aim.day!))
          : aimTitle(aim),
      text: switch (aim.kind) {
        AimKind.protein => [
            WeekRecapCopy.proteinNow(recap.week.protein ?? 0,
                running: recap.running),
            if (recap.proteinGrams case final g?) WeekRecapCopy.gramsStay(g),
          ].join(' '),
        _ => [
            rankName != null
                ? WeekRecapCopy.oneToRank(rankName)
                : WeekRecapCopy.workoutLine(aim.workout!,
                    clock: clock == null ? null : clockWords(clock),
                    minutes: recap.next?.minutes),
            if (restart) WeekRecapCopy.allIAsk,
          ].join(' '),
      },
      button: restart ? WeekRecapCopy.imIn : WeekRecapCopy.aimForIt,
      onPressed: () => WeeklyAimStore.instance
          .take(mondayAfter(recap.monday), aim),
      second: TextButton(
        onPressed: () => setState(() => _notNow = true),
        child: Text(WeekRecapCopy.notThisWeek,
            style: AppTypography.body.copyWith(color: AppColors.textDim)),
      ),
    );
  }

  Widget _taken(WeekRecap recap, WeeklyAim aim, FinishRankRow? rank) {
    final protein = aim.kind == AimKind.protein;
    final day = aim.day == null ? null : weekdayOf(aim.day!);
    final rankName = _rankAfter(aim, rank);
    final home =
        recap.running ? WeekRecapCopy.onHomeTomorrow : WeekRecapCopy.onHome;
    final remindAt = protein
        ? null
        : workoutReminderReaching(ref.watch(userProfileProvider));
    return _aimCard(
      done: true,
      eyebrow: aim.kind == AimKind.restart && day != null
          ? WeekRecapCopy.seeYou(day)
          : WeekRecapCopy.isSet,
      title: aim.kind == AimKind.restart && day != null
          ? WeekRecapCopy.restartAim(day)
          : aimTitle(aim),
      text: [
        if (rankName != null && day != null)
          WeekRecapCopy.finishForRank(day, rankName)
        else
          remindAt == null
              ? home
              : WeekRecapCopy.remindAt(clockWords(clockOfMinute(remindAt))),
        if (protein)
          if (recap.proteinGrams case final g?) WeekRecapCopy.gramsStay(g),
        if (aim.kind == AimKind.restart) WeekRecapCopy.allIAsk,
      ].join(' '),
      button: protein ? WeekRecapCopy.seeOnHome : WeekRecapCopy.backHome,
      onPressed: () => context.go('/home'),
    );
  }

  Widget _aimCard({
    required String eyebrow,
    required String title,
    required String text,
    required String button,
    required VoidCallback onPressed,
    bool done = false,
    Widget? second,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: WardCard(
          variant: WardCardVariant.hero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (done) ...[
                    const Icon(Icons.check_circle,
                        size: 18, color: AppColors.ok),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(eyebrow.toUpperCase(),
                        style: AppTypography.mono.copyWith(
                            color: done ? AppColors.ok : AppColors.accent,
                            letterSpacing: 2)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(title, style: AppTypography.h2),
              const SizedBox(height: 6),
              Text(text,
                  style:
                      AppTypography.body.copyWith(color: AppColors.textDim)),
              const SizedBox(height: 16),
              WardButton(label: button, onPressed: onPressed),
              ?second,
            ],
          ),
        ),
      );
}
