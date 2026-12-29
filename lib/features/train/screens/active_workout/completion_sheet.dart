part of 'screen.dart';

// ── Workout Completion Screen ────────────────────────────────────
// Shown when data.isComplete == true. One headline (first workout, else four
// weeks done, else records, else the day), what this FINISH saved, the rank
// row, share, and the way out. Scrolls when tall.

Widget _buildCompleteScreen(
  BuildContext context,
  WidgetRef ref,
  ActiveWorkoutData data,
) {
  // Watched here, not inside the LayoutBuilder callback (that runs in layout).
  final week = ref.watch(calendarWeekProvider);
  final firstName = _finishFirstName(ref.watch(userProfileProvider));
  final rank = ref.watch(finishRankProvider);
  final next = ref.watch(nextCardProvider);
  // Both watched: the booked state must outlive the offer.
  final booked = ref.watch(weekBookedShownProvider(WeekSurface.finish));
  final showWeek = ref.watch(weekOfferProvider) != null || booked;
  final hasCard = showWeek || next != null;
  final reviewLink = _finishLink('REVIEW WORKOUT',
      () => ref.read(activeWorkoutProvider.notifier).reopenWorkout());

  return Scaffold(
    backgroundColor: AppColors.bg,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ..._finishHeadline(data, week, firstName),
                  const SizedBox(height: 24),
                  _finishNumbers(data),
                  if (rank != null) ...[
                    const SizedBox(height: 16),
                    _finishRank(rank),
                  ],
                  const SizedBox(height: 24),
                  if (showWeek) ...[
                    WeekOfferCard(
                        surface: WeekSurface.finish,
                        onDone: () => _leaveFinishForHome(context, ref)),
                    const SizedBox(height: AppSpacing.inlineGap),
                  ] else if (next != null) ...[
                    NextWorkoutCard(
                      next: next,
                      onThere: (goodbye) =>
                          _leaveFinishForHome(context, ref, goodbye: goodbye),
                    ),
                    const SizedBox(height: AppSpacing.inlineGap),
                  ],
                  // Share Your Session button — opens Workout Receipt sheet
                  WardButton(
                    label: 'SHARE YOUR SESSION',
                    variant: WardButtonVariant.outline,
                    onPressed: () => _showWorkoutReceipt(context, data,
                        // OI-538 4e-i-b2a-i: read at the tap, after
                        // completeWorkout returned and invalidated the PR list.
                        prFlags: ref.read(devicePrFlagsProvider)),
                  ),
                  // With a next-workout card its button is the one gold
                  // button, and these two are links.
                  if (!hasCard) ...[
                    const SizedBox(height: AppSpacing.inlineGap),
                    WardButton(
                      label: 'BACK TO HOME',
                      onPressed: () => _leaveFinishForHome(context, ref),
                    ),
                    const SizedBox(height: 16),
                    reviewLink,
                  ] else ...[
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 32,
                      runSpacing: 12,
                      children: [
                        reviewLink,
                        _finishLink('BACK TO HOME',
                            () => _leaveFinishForHome(context, ref)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The Train tab keeps its last location, so reset it before leaving for Home:
/// otherwise it would reopen on the active workout with no workout.
void _leaveFinishForHome(BuildContext context, WidgetRef ref,
    {String? goodbye}) {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  ref.read(activeWorkoutProvider.notifier).cancelWorkout();
  router.go('/train');
  WidgetsBinding.instance.addPostFrameCallback((_) => router.go('/home'));
  if (goodbye != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(goodbye)));
  }
}

Widget _finishLink(String label, VoidCallback onTap) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            style: AppTypography.monoXs.copyWith(
              color: AppColors.accent,
              letterSpacing: 2,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.accent,
            ),
          ),
        ),
      ),
    );

/// The first name to greet with; null with none ('User' is the placeholder).
String? _finishFirstName(Map<String, dynamic> profile) {
  final full = profile['full_name'];
  if (full is! String) return null;
  final first = full.trim().split(' ').first;
  return first.isEmpty || first == 'User' ? null : first;
}

Widget _finishEyebrow(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: AppTypography.mono.copyWith(
        color: AppColors.accent,
        letterSpacing: 2.5,
      ),
    );

List<Widget> _finishHeadline(
  ActiveWorkoutData data,
  List<CalendarDayData> week,
  String? firstName,
) {
  final summary = data.finishSummary;
  final records = summary?.records ?? const <FinishPrRecord>[];
  // The two earned moments stand above the records, which then list below.
  final below = data.detectedPRs.isEmpty
      ? const <Widget>[]
      : [const SizedBox(height: 18), ..._finishRecordList(data.detectedPRs)];
  if (summary != null && summary.firstWorkout) {
    return [
      FinishMedal(
        engraving: 'First Rep · ${_finishDate(summary.sessionDate)}',
        earnedBy: summary,
      ),
      const SizedBox(height: 14),
      _finishEyebrow('BADGE EARNED'),
      const SizedBox(height: 6),
      Text('First Rep', style: AppTypography.h1),
      const SizedBox(height: 6),
      _finishNote('You committed'
          '${firstName == null ? '' : ', $firstName'}. Then you showed up.'),
      ...below,
    ];
  }
  final fourWeeks = summary?.fourWeeks;
  if (fourWeeks != null) {
    final of = '${fourWeeks.done} of '
        '${countLabel(fourWeeks.planned, 'workout')}'
        '${firstName == null ? '' : ', $firstName'}.';
    return [
      _finishEyebrow('PHASE 1 COMPLETE'),
      const SizedBox(height: 10),
      Text('Four weeks done.',
          textAlign: TextAlign.center,
          style: AppTypography.h1.copyWith(fontSize: 34)),
      const SizedBox(height: 8),
      _finishNote(fourWeeks.done == fourWeeks.planned
          ? '$of That is a habit now.'
          : of),
      const SizedBox(height: 16),
      Row(
        children: [
          for (var i = 0; i < fourWeeks.weekDone.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            _finishWeekCell(i + 1, fourWeeks.weekDone[i]),
          ],
        ],
      ),
      ...below,
    ];
  }
  if (records.length == 1) {
    final r = records.first;
    return [
      _finishEyebrow('NEW PERSONAL RECORD'),
      const SizedBox(height: 8),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(r.text,
            style: AppTypography.h1.copyWith(fontSize: 56)),
      ),
      const SizedBox(height: 4),
      Text(r.name, textAlign: TextAlign.center, style: AppTypography.h2),
      if (r.earlierText.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          r.isReps
              ? 'Up from ${r.earlierText} in one set'
              : 'Up from ${r.earlierText}',
          textAlign: TextAlign.center,
          style: AppTypography.body.copyWith(color: AppColors.textDim),
        ),
      ],
    ];
  }
  if (data.detectedPRs.isNotEmpty) {
    return _finishRecordList(data.detectedPRs);
  }

  // The week line only when the strip holds the day this was saved under and
  // draws it done: not for a session saved on a past week, or one that could
  // not be marked.
  final sessionDate = data.finishSummary?.sessionDate;
  final dayKey = sessionDate == null ? null : istDateStr(sessionDate);
  final dayDone = week.any((d) =>
      istDateStr(d.date) == dayKey &&
      d.status == CalendarDayStatus.completed);
  final counts = weekTrainingCounts(week.map((d) => d.status));
  final name = data.workoutDay?.name ?? 'Workout';
  return [
    _finishEyebrow('WORKOUT COMPLETE'),
    const SizedBox(height: 10),
    Text(
      '$name is done.',
      textAlign: TextAlign.center,
      style: AppTypography.h1.copyWith(fontSize: 34),
    ),
    if (dayDone) ...[
      const SizedBox(height: 8),
      Text(
        'That is ${counts.done} of ${counts.planned} this week'
        '${firstName == null ? '' : ', $firstName'}.',
        textAlign: TextAlign.center,
        style: AppTypography.body.copyWith(color: AppColors.textDim),
      ),
      const SizedBox(height: 18),
      const WeeklyCalendar(),
    ],
  ];
}

/// "{n} NEW PERSONAL RECORDS" and every record.
List<Widget> _finishRecordList(List<String> prs) => [
      _finishEyebrow('${prs.length} NEW PERSONAL '
          '${prs.length == 1 ? 'RECORD' : 'RECORDS'}'),
      const SizedBox(height: 10),
      WardCard(
        variant: WardCardVariant.hero,
        child: Column(
          children: [
            for (final pr in prs)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(pr,
                    textAlign: TextAlign.center,
                    style: AppTypography.h3.copyWith(fontSize: 13)),
              ),
          ],
        ),
      ),
    ];

Widget _finishNote(String text) => Text(
      text,
      textAlign: TextAlign.center,
      style: AppTypography.body.copyWith(color: AppColors.textDim),
    );

/// "28 DEC 2026", as engraved on the medal.
String _finishDate(DateTime d) {
  const months = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', //
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

Widget _finishWeekCell(int week, bool done) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
        decoration: BoxDecoration(
          color: done ? AppColors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(
              color: done
                  ? AppColors.accent.withValues(alpha: 0.33)
                  : AppColors.line2),
        ),
        child: Column(
          children: [
            Icon(done ? Icons.check : Icons.remove,
                size: 16,
                color: done ? AppColors.accent : AppColors.textDim),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('WEEK $week',
                  style: AppTypography.monoXs.copyWith(
                      color: done ? AppColors.accent : AppColors.textDim)),
            ),
          ],
        ),
      ),
    );

/// The next rank, how far the streak is, and what is still needed.
Widget _finishRank(FinishRankRow rank) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(rank.title.toUpperCase(),
                  style: AppTypography.mono
                      .copyWith(color: AppColors.accent, letterSpacing: 2)),
            ),
            Text('${rank.have} of ${rank.need}',
                style:
                    AppTypography.mono.copyWith(color: AppColors.textDim)),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: rank.have / rank.need,
          minHeight: 4,
          color: AppColors.accent,
          backgroundColor: AppColors.line2,
        ),
        const SizedBox(height: 6),
        _finishNote(rank.line),
      ],
    );

/// SETS, TIME and how much was done, from what this FINISH saved.
Widget _finishNumbers(ActiveWorkoutData data) {
  final summary = data.finishSummary;
  final stat = summary == null
      ? null
      : headlineStatOf(
          volumeKg: summary.volumeKg,
          reps: summary.reps,
          seconds: summary.seconds);
  final (String, String)? amount = switch (stat?.kind) {
    'VOLUME' => (
        stat!.kg >= 1000
            ? '${(stat.kg / 1000).toStringAsFixed(1)} t'
            : '${stat.kg.toStringAsFixed(0)} kg',
        'LIFTED'
      ),
    'REPS' => ('${stat!.reps}', 'REPS'),
    // A time-only session already shows TIME.
    _ => null,
  };
  return Row(
    children: [
      _finishBox('${summary?.sets ?? data.completedSets}', 'SETS'),
      const SizedBox(width: 10),
      _finishBox(summary?.time ?? data.timerFormatted, 'TIME'),
      if (amount != null) ...[
        const SizedBox(width: 10),
        _finishBox(amount.$1, amount.$2),
      ],
    ],
  );
}

Widget _finishBox(String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: AppColors.bgRaise,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(color: AppColors.line2),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: AppTypography.h2),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.textDim,
                  letterSpacing: 2.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );

void _showWorkoutReceipt(BuildContext context, ActiveWorkoutData data,
    {DevicePrFlags? prFlags}) {
  // APK Test #12.6 — prefer the Hive-backed receipt builder when
  // [completeWorkout] has already persisted the logs. It populates
  // perSetBreakdown (giving WardSetChips real per-set chips) and
  // computes volume from the exact per-set sum the cloud projection
  // ships. Falls back to the in-memory builder when Hive somehow
  // lacks the logs (e.g. write-failure or no workoutDay date).
  // The day the session was saved under (a missed day done today is today),
  // not the plan day it came from.
  final workoutDate =
      data.finishSummary?.sessionDate ?? data.workoutDay?.date;
  WorkoutReceiptData? receiptData;
  if (workoutDate != null) {
    receiptData =
        WorkoutReceiptData.fromExerciseLogs(workoutDate, prFlags: prFlags);
  }
  receiptData ??= WorkoutReceiptData.fromActiveWorkout(
    data,
    // ignore: deprecated_member_use — singleton read until full provider migration
    phase: workoutDate != null
        ? WorkoutScheduleReadService.instance.phaseForDate(workoutDate)
        : null,
  );
  WorkoutReceiptSheet.show(context, receiptData);
}
