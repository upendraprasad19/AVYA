part of 'screen.dart';

// ── Workout Completion Screen ────────────────────────────────────
// Shown when data.isComplete == true. One headline (records, else the day),
// what this FINISH saved, share, and the way out. Scrolls when tall.

Widget _buildCompleteScreen(
  BuildContext context,
  WidgetRef ref,
  ActiveWorkoutData data,
) {
  // Watched here, not inside the LayoutBuilder callback (that runs in layout).
  final week = ref.watch(calendarWeekProvider);
  final firstName = _finishFirstName(ref.watch(userProfileProvider));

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
                  const SizedBox(height: 24),
                  // Share Your Session button — opens Workout Receipt sheet
                  WardButton(
                    label: 'SHARE YOUR SESSION',
                    variant: WardButtonVariant.outline,
                    onPressed: () => _showWorkoutReceipt(context, data,
                        // OI-538 4e-i-b2a-i: read at the tap, after
                        // completeWorkout returned and invalidated the PR list.
                        prFlags: ref.read(devicePrFlagsProvider)),
                  ),
                  const SizedBox(height: AppSpacing.inlineGap),
                  WardButton(
                    label: 'BACK TO HOME',
                    onPressed: () => _leaveFinishForHome(context, ref),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => ref
                        .read(activeWorkoutProvider.notifier)
                        .reopenWorkout(),
                    child: Text(
                      'REVIEW WORKOUT',
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 2,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.accent,
                      ),
                    ),
                  ),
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
void _leaveFinishForHome(BuildContext context, WidgetRef ref) {
  final router = GoRouter.of(context);
  ref.read(activeWorkoutProvider.notifier).cancelWorkout();
  router.go('/train');
  WidgetsBinding.instance.addPostFrameCallback((_) => router.go('/home'));
}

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
  final records = data.finishSummary?.records ?? const <FinishPrRecord>[];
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
    return [
      _finishEyebrow(
          '${data.detectedPRs.length} NEW PERSONAL ${data.detectedPRs.length == 1 ? 'RECORD' : 'RECORDS'}'),
      const SizedBox(height: 10),
      WardCard(
        variant: WardCardVariant.hero,
        child: Column(
          children: [
            for (final pr in data.detectedPRs)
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
