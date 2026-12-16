part of 'screen.dart';

/// The Train week-list row's day-swap trailing slot: the [DaySwapRowTrailing]
/// widget (a fixed 32 dp ⇅ slot) plus the 8px gap it needs before the EX count
/// — or an empty list when [date] is null (no real calendar date) or the kill
/// switch is set. Extracted as a top-level
/// function (rather than left inline in `_buildCompactRow`) so it is
/// directly testable: `_buildCompactRow`/`_buildCompactWeekRows` are private
/// extension methods on `_TrainScreenState` and cannot be pumped from a
/// test in another library, but a top-level function declared in a `part
/// of` file is visible to anyone importing `screen.dart` (task-25-fix1, F2 —
/// the caller must not add layout residue when the kill switch is off).
///
/// task-25-fix2 (coordinator correction, spec lines ~217/699/736,
/// task-25-brief.md design decision 3): the kill switch
/// (`disable_day_swap_train_ui`) stops NEW swaps — it hides the ⇅
/// affordance and the drag interaction — but it must not hide the "⇄
/// MOVED" tag of a swap that already happened, because that tag is a
/// DISPLAY of past state, not an affordance. So with the switch off this
/// slot is empty ONLY when the day is not already moved; a moved,
/// not-yet-completed day still gets [DaySwapRowTrailing] (which itself
/// hides the ⇅ when the switch is off, via `enabled && state.movable`) so
/// its MOVED tag keeps showing. `SwapService.instance.weekStates` is read
/// directly (not through `daySwapWeekProvider`) because this is a plain
/// function, not a widget — it uses the exact same `DaySwapDayState.isMoved`
/// (`DaySwapRules.isMoved`, DONE-wins-over-MOVED already baked in there) that
/// [DaySwapRowTrailing] itself watches via the provider, so both sides agree
/// on one canonical predicate.
List<Widget> daySwapRowTrailingSlot(String? date) {
  if (date == null) return const [];
  // The kill switch hides the ⇅ affordance; the moved mark is drawn beside the
  // name by [DaySwapMovedMark] and is not part of this slot.
  if (!daySwapTrainUiEnabled()) return const [];
  return [
    DaySwapRowTrailing(date: date),
    const SizedBox(width: 8),
  ];
}

/// Wraps [card] with the day-swap allowance-line footer beneath it — a
/// separate `Column` (card + 8px gap + [DaySwapAllowanceLine]) ONLY when the
/// switch is on and the week has at least one real calendar date
/// ([anyDatedIstDate] non-null). Otherwise returns [card] itself, unchanged
/// — byte-identical to the pre-feature tree (task-25-fix1, F2): merely
/// having [DaySwapAllowanceLine] render `SizedBox.shrink()` when the switch
/// is off was not enough, because the 8px gap before it and the enclosing
/// `Column` (whose default `mainAxisSize.max` differs from `WardCard` alone)
/// were still being added unconditionally.
Widget wrapWithDaySwapAllowanceFooter(Widget card, String? anyDatedIstDate) {
  if (anyDatedIstDate == null || !daySwapTrainUiEnabled()) return card;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      card,
      const SizedBox(height: 8),
      DaySwapAllowanceLine(anyDateInWeek: anyDatedIstDate),
    ],
  );
}

extension _WeekRows on _TrainScreenState {
  // ── 3. Compact Week Rows ──────────────────────────────────────

  Widget _buildCompactWeekRows(
      BuildContext context, List<WorkoutDayData> weekDays,
      {bool showAllowanceFooter = true}) {
    final todayStr = istTodayStr();
    final expandedIdx = ref.watch(expandedDayProvider);
    final firstDated = weekDays.where((d) => d.date != null).toList();
    // Coach workout parity 1b (OI-490): which dates hold an exercise log, from
    // ONE key pass per build (never a per-row scan), so a not-done day's logs
    // are visible (today: LOGGED SO FAR + COMPLETE WORKOUT; a rest row: its
    // logs inline; a past day: the preview sheet).
    final logDates = WorkoutReadService.instance.datesWithExerciseLogs();
    bool hasLogs(WorkoutDayData d) =>
        d.date != null && logDates.contains(istDateStr(d.date!));

    final card = WardCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (int i = 0; i < weekDays.length; i++) ...[
            _buildCompactRow(
                context, weekDays[i], todayStr, i, hasLogs(weekDays[i])),
            // Inline expanded exercises for completed days (W5)
            if (expandedIdx == i && weekDays[i].isDone && weekDays[i].date != null)
              _buildExpandedExercises(weekDays[i]),
            // Inline expanded preview + Start Workout for today-planned
            // (1b: with LOGGED SO FAR + COMPLETE WORKOUT once something is
            // logged)
            if (expandedIdx == i &&
                !weekDays[i].isDone &&
                !weekDays[i].isRest &&
                weekDays[i].date != null &&
                _formatDateKey(weekDays[i].date!) == todayStr)
              _buildPlannedExpansion(
                  context, weekDays[i], hasLogs(weekDays[i])),
            // 1b: a not-done rest row with logs shows them inline (never a
            // Complete button: a rest day is not a counted workout).
            if (expandedIdx == i &&
                !weekDays[i].isDone &&
                weekDays[i].isRest &&
                hasLogs(weekDays[i]))
              _buildLoggedRestExpansion(weekDays[i]),
            if (i < weekDays.length - 1)
              const WardRule(margin: EdgeInsets.zero),
          ],
        ],
      ),
    );

    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
      // Day-swap allowance line (Task 25) — added only when the kill switch
      // is on and the week has a dated day; otherwise `card` is returned
      // unchanged (F2).
      child: wrapWithDaySwapAllowanceFooter(
        card,
        // A past week (docs/plans/train-past-week-in-place.md D4) has no swap allowance to show.
        showAllowanceFooter && firstDated.isNotEmpty
            ? istDateStr(firstDated.first.date!)
            : null,
      ),
    );
  }

  /// The line above a past week's list: `PHASE IV · WEEK 1 · OCT 12–18`, announced when it changes so a
  /// screen-reader user hears which week the list now shows. [pastWeekRangeLabel] is the chip's own range.
  Widget _buildPastWeekLabel(PastWeekSelection sel) {
    final text = 'PHASE ${phaseRoman(sel.phaseNumber)} \u00b7 WEEK ${sel.weekInPhase}'
        ' \u00b7 ${pastWeekRangeLabel(sel.phaseStart, sel.weekInPhase).toUpperCase()}';
    return Padding(
      key: const ValueKey('past-week-label'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: AppTypography.monoXs.copyWith(
            color: AppColors.accent,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
      ),
    );
  }

  /// A picked past week that has no row left to show.
  Widget _buildPastWeekEmpty() => Padding(
        key: const ValueKey('past-week-empty'),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screenPadding, vertical: 12),
        child: Text(
          WardroomCopy.trainPastWeekEmpty,
          style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
        ),
      );

  Widget _buildCompactRow(BuildContext context, WorkoutDayData day,
      String todayStr, int dayIndex, bool hasLogs) {
    // Determine if this is today
    bool isToday = false;
    if (day.date != null) {
      final dayStr = istDateStr(day.date!);
      isToday = dayStr == todayStr;
    }

    // 3-letter day name
    String dayLabel = '';
    if (day.date != null) {
      const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      dayLabel = dayNames[day.date!.weekday - 1];
    } else {
      dayLabel = 'D${day.dayNumber}';
    }

    // Determine if this day is in the past
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final isPast = day.date != null && day.date!.isBefore(todayDate);

    // Coach workout parity 1b: DONE before REST everywhere in the row. A
    // counted rest-type row (a template finished on a rest day, a synthesised
    // `logged` row) is a done workout: DONE chip, its name, its EX count, its
    // logs on tap. Only a NOT-done rest row renders as rest.
    final restNotDone = day.isRest && !day.isDone;
    // Today's planned row once something is logged: IN PROGRESS.
    final inProgress = isToday && !day.isDone && !day.isRest && hasLogs;
    // A not-done rest row with logs: LOGGED, expandable.
    final restLogged = restNotDone && hasLogs;

    // Status
    _RowStatus status;
    if (day.isDone) {
      status = _RowStatus.done;
    } else if (day.isRest) {
      status = _RowStatus.rest;
    } else if (isToday) {
      status = _RowStatus.today;
    } else if (isPast) {
      status = _RowStatus.missed;
    } else {
      status = _RowStatus.planned;
    }

    // Today's incomplete workout navigates to active workout;
    // completed days expand inline (W5); future/past show preview; rest days show recovery sheet
    final content = GestureDetector(
      onTap: () {
        if (day.isDone) {
          // Completed days (a counted rest-type row too, 1b) expand inline to
          // show logged exercises (W5)
          ref.read(expandedDayProvider.notifier).toggle(dayIndex);
        } else if (day.isRest) {
          // 1b: a rest row with logs expands to them; otherwise the sheet.
          if (restLogged) {
            ref.read(expandedDayProvider.notifier).toggle(dayIndex);
          } else {
            _showRestDaySheet(context);
          }
        } else if (isToday) {
          // Today's planned workout: expand inline preview with Start Workout button
          ref.read(expandedDayProvider.notifier).toggle(dayIndex);
        } else {
          _showExercisePreviewSheet(context, day);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: status == _RowStatus.missed ? 0.6 : 1.0,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: isToday
              ? const BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: AppColors.accent,
                      width: 2,
                    ),
                  ),
                )
              : null,
          child: Row(
            children: [
              // Day name
              SizedBox(
                width: 36,
                child: Text(
                  dayLabel.toUpperCase(),
                  style: AppTypography.monoXs.copyWith(
                    color: restNotDone
                        ? AppColors.textDim.withValues(alpha: 0.5)
                        : AppColors.textDim,
                    letterSpacing: 1.5,
                  ),
                ),
              ),

              // Workout name + the ⇄ moved mark (same mark as Home's calendar).
              // The mark never shrinks; the name takes what is left.
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        restNotDone ? 'Rest' : day.name,
                        style: (restNotDone
                                ? AppTypography.bodySm
                                : AppTypography.h3.copyWith(fontSize: 14))
                            .copyWith(
                          color: restNotDone
                              ? AppColors.textDim.withValues(alpha: 0.5)
                              : AppColors.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (day.date != null)
                      DaySwapMovedMark(date: istDateStr(day.date!)),
                  ],
                ),
              ),

              // Day-swap trailing control: the ⇅ affordance (Task 24/25), a
              // fixed 32 dp slot. Skipped for a day with no real calendar
              // date and when the kill switch is set — see
              // daySwapRowTrailingSlot's doc comment.
              ...daySwapRowTrailingSlot(
                  day.date != null ? istDateStr(day.date!) : null),

              // Exercise count: a fixed 40 dp box (empty for a rest row) so the
              // ⇅ column and the status column line up down the list.
              SizedBox(
                width: 40,
                child: restNotDone
                    ? null
                    : Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${day.exerciseCount} EX',
                          style: AppTypography.monoXs.copyWith(
                            color: AppColors.textDim,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 12),

              // Status indicator
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 78),
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: _buildStatusIndicator(
                    status,
                    isExpanded: (status == _RowStatus.done ||
                            status == _RowStatus.today ||
                            restLogged) &&
                        ref.watch(expandedDayProvider) == dayIndex,
                    inProgress: inProgress,
                    restLogged: restLogged,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (day.date == null) return content;
    return DaySwapDragWrapper(date: istDateStr(day.date!), child: content);
  }

  Widget _buildStatusIndicator(_RowStatus status,
      {bool isExpanded = false,
      bool inProgress = false,
      bool restLogged = false}) {
    switch (status) {
      case _RowStatus.done:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WardChip(label: 'DONE', tone: WardChipTone.ok),
            const SizedBox(width: 2),
            Icon(
              isExpanded ? Icons.expand_less : Icons.expand_more,
              size: 16,
              color: AppColors.ok.withValues(alpha: 0.6),
            ),
          ],
        );
      case _RowStatus.today:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WardChip(
                label: inProgress ? WardroomCopy.trainInProgressChip : 'TODAY',
                tone: WardChipTone.gold),
            const SizedBox(width: 2),
            Icon(
              isExpanded ? Icons.expand_less : Icons.expand_more,
              size: 16,
              color: AppColors.accent.withValues(alpha: 0.6),
            ),
          ],
        );
      case _RowStatus.planned:
        // Handoff: small circle outline only — no chip.
        return Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.textGhost,
              width: 1.5,
            ),
          ),
        );
      case _RowStatus.missed:
        // Handoff: row opacity already at 60%; render a muted minus.
        return Text(
          '\u2014',
          style: AppTypography.monoXs.copyWith(
            color: AppColors.bad.withValues(alpha: 0.6),
            letterSpacing: 1,
          ),
        );
      case _RowStatus.rest:
        if (!restLogged) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const WardChip(
                label: WardroomCopy.trainLoggedChip,
                tone: WardChipTone.neutral),
            const SizedBox(width: 2),
            Icon(
              isExpanded ? Icons.expand_less : Icons.expand_more,
              size: 16,
              color: AppColors.textDim.withValues(alpha: 0.6),
            ),
          ],
        );
    }
  }
}
