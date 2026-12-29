# First month, piece 1c: first-workout medal, four-weeks headline, rank row

Tier M. Inline, one worktree, branch `fm-finish-moments`, PR into `develop`. Agreed by the founder
2026-12-28. Builds on 1b (`FinishSummary`, `_buildCompleteScreen`).

## Headline order

1. first workout ever, 2. four weeks done, 3. new record(s), 4. the day (1b). On 1 and 2 the session's
records are listed below the headline (the same lines, under `NEW PERSONAL RECORD(S)`).

## 1. First workout

- `FinishSummary.firstWorkout`, set in `_persistCompletionWrites` after the bookkeeping. All of:
  `mark.success && mark.newlyCompleted`; the Hive owner unchanged; `BadgeId.firstWorkout` was NOT
  unlocked before the mark (read first, so "BADGE EARNED" is never said of an old badge);
  `WorkoutReadService.completedWorkoutDayCount() == 1`; and the history can be trusted:
  `SyncService.ownLogsBackForCurrentUser` (the repo's gate for judging a user's own logs, OI-744), OR
  the account is under 14 days old, so a new user training offline still gets it. The age comes from
  `SupabaseService.currentUser.createdAt` through a static `debugAccountCreatedAt` seam; an unknown
  date means not new. Any read that throws means no medal. No badge plumbing: that
  count is what unlocks "First Rep".
- Headline: medal, `BADGE EARNED`, `First Rep`, `You committed, {name}. Then you showed up.` (no name:
  `You committed. Then you showed up.`).
- `widgets/finish_medal.dart`: a `CustomPainter` seal from the design source: double gold ring, 72
  compass ticks, `FIRST REP · {date}` engraved round it, `Icons.fitness_center` in the middle, colours
  from the accent tokens. It lands in 0.6 s (scale and fade) with one `HapticFeedback.mediumImpact`;
  no animation when `MediaQuery.disableAnimations`. Once per summary object: returning from REVIEW
  shows it still and silent.

## 2. Four weeks done

- Pure `fourWeeksOf({sessionDate, weeks, currentPhase})` in
  `lib/features/train/services/finish_moments.dart`. `weeks` = the schedule rows of weeks 1-4
  (`WorkoutScheduleReadService.getWeek`). Days compared by `istDateStr`; hold rows ignored.
  Null unless: the session day is one of week 4's dates (so a `logged` row without `week` counts);
  the phase (`phase` on a week-4 row, else `currentPhase`, else 1) is 1; and no week-4 training row
  dated AFTER the session day is still open (status neither `completed` nor `skipped`).
  `planned` = training rows (`PlanEngineFlags.isRestDayConsideringLogged` false) in weeks 1-4;
  `done` = all `completed` rows of any type, capped at `planned` (a missed day done on a rest day is
  saved on the rest row); `weekDone[i]` = week i+1 has a completed row. Null when `planned` or `done`
  is 0.
- At save time only when `mark.success && mark.newlyCompleted`, `ownLogsBackForCurrentUser`, the owner
  is unchanged, and `userBox['phase1_four_weeks_shown']` is not true; a non-null result sets that key.
  It is shown once while signed in: sign-out clears `userBox`, so signing back in during week 4 can
  show it once more on a later newly completed day. Accepted. Stored as `FinishSummary.fourWeeks`.
- Headline: `PHASE 1 COMPLETE`, `Four weeks done.`, `{done} of {planned} workouts, {name}. That is a
  habit now.` when done == planned, else `{done} of {planned} workouts, {name}.`, and four cells
  `Week 1..4`, ticked where `weekDone`.
- Known limit, kept: someone who skips the last week-4 training day and does nothing else that week
  never gets this headline. Piece 1e (after week 4) is the screen that speaks to them.

## 3. Rank row (under the three boxes, on every variant)

- Pure `finishRankRow(NextRankView)` in the same file. Null unless `NextRankReady` with
  `inputsNotReady` false, a `streakAtLeast` gate for the next rank, no `otherGatesOpen`, and something
  still unmet. `need` = the gate's streak, `have` = min(streak, need), `weeksLeft` =
  `entry.minWeeks - walkWeeks`. Lines: `{k} more streak day(s) and you are promoted.`; weeks also short
  `{k} more streak day(s) and {w} more week(s) of service.`; streak met `Keep your streak: {w} more
  week(s) of service.`
- `finishRankProvider` (autoDispose) returns null until the restore has settled (the gate the
  bookkeeping uses: a partial history gives a wrong streak); else
  `finishRankRow(RankService.instance.nextRankView(streakDays: ref.watch(streakProvider)))`, the coach
  snapshot's call (rule 25). It also watches `userProfileProvider`, which a promotion invalidates, and
  `restoreCompletedTickProvider`.
- Row: rank name, `{have} of {need}`, a progress bar, the line. Null: no row.

## Tests

`test/contracts/first_month_finish_moments_behavioral_test.dart`, pinned dates:
- `fourWeeksOf`: last week-4 training day; a later open training day -> null; a later `skipped` one does
  not block; a missed day done on a rest row counts; week 3 date -> null; phase 2 -> null; hold rows
  ignored; a `logged` session row without `week` inside week 4 counts.
- `finishRankRow`: the three lines; null for failed, not ready, other gates open, officer rank, nothing
  unmet. `finishRankProvider`: null before the restore settles; refreshes on a profile change.
- real `completeWorkout` on real Hive: first ever -> `firstWorkout`; a second day -> false; a second
  session the same day -> false; badge already unlocked -> false; own logs not back on an old account ->
  false, on a new one -> true; a seeded earlier `wlog_` day with the badge still locked -> false (the
  count check's own case). Four weeks: the last training day gives the numbers and sets the flag; a
  second newly completed week-4 day (a rest day after it) -> null (the flag's case); the flag deleted
  and the same day finished again -> null (`newlyCompleted`'s case).
- widget: medal headline with records below it; four-weeks headline with cells and records below; medal
  still and silent after REVIEW (haptics counted on the platform channel); animations disabled; rank
  row shown / absent; no overflow 360x640 at 2x text. The 1b widget tests stay green.
Mutations: the count check; the badge-before check; `newlyCompleted` on four weeks; the once flag; the
own-logs gate on four weeks; the settled gate on the rank row; the later-open-day check; the cap on `done`; the
`otherGatesOpen` check; records above the medal.

Review 3 additions: a week-4 last-day finish with own logs not back -> null and no flag; all training
rows completed plus one completed rest row (the cap); the rank row's before-settle case seeds an
onboarding stamp and `last_workout_date`, and shows a row once settled.
`streak_decay_restore_settled_marker_writer_to_reader_test.dart` pins the lib files that read
`restoreSettledForCurrentUser` and `ownLogsBackForCurrentUser`: add the new readers to both sets.

Accepted limit: an account under 14 days old, reinstalled or on a second phone before its history is
back, can see the First Rep medal again.

## Records

Rule rows (new lib files need a rule topic), `docs/sot_registry.yaml` reader rows and line cites.
