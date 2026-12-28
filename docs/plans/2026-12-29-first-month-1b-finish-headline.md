# First month, piece 1b: finish screen headline and numbers

Tier M. Inline, one worktree, branch `fm-finish-top`, PR into `develop`.
Agreed by the founder 2026-12-28. Out of this slice, in later slices of piece 1: first-workout
medal and week-4 headlines, rank row, next-workout card, week-4 offer, promotion screen.

## Screen, top to bottom (`completion_sheet.dart`, `_buildCompleteScreen`)

The body becomes scrollable (centred when short): `LayoutBuilder` > `SingleChildScrollView` >
`ConstrainedBox(minHeight)` > `Column`. Everything numeric below comes from the save-time summary.

1. Headline, one of:
   - exactly one record: eyebrow `NEW PERSONAL RECORD`, the value large (`82.5 kg`, `12 reps`),
     exercise name, `Up from 80 kg` (`Up from 10 reps in one set` for reps);
   - two or more: `{n} NEW PERSONAL RECORDS` and every record listed (the same lines as today);
   - none: `WORKOUT COMPLETE`, `{workout name} is done.`, and the week block: `That is N of M this
     week, {name}.` plus the Home week strip (`WeeklyCalendar`, no tap handlers). The week block shows
     ONLY when the strip holds the summary's session date and draws it completed. That leaves it out
     when the workout was saved on a past week (begun Sunday, finished Monday) or could not be marked
     done. An extra workout on a rest day counts in both N and M, as Home and the coach count it.
2. Three boxes: `SETS`, `TIME` (the summary's saved set count and timer text), and, from the summary's
   volume: `LIFTED` (`4.2 t` from 1000 kg, else `820 kg`); with under 0.5 kg, total `REPS`
   (piece 1a's `headlineStat`); a time-only session shows two boxes (the TIME result is not repeated).
   These are this session's saved sets. The share card adds up the whole day, as today.
3. `SHARE YOUR SESSION` (outline, code unchanged: two tests pin it), `BACK TO HOME` (gold),
   `REVIEW WORKOUT` link (unchanged). The check icon and `Workout Complete!` go.
   `BACK TO HOME`: `cancelWorkout()`, then `go('/train')` and, on the next frame, `go('/home')`, with the
   router captured first. The shell keeps each tab's last location, so going straight to `/home` would
   leave the Train tab on `/train/active-workout` with no workout.

## Data

- One save-time summary, `ActiveWorkoutData.finishSummary` (null until saved): `sessionDate` (the day
  `completeWorkout` saves under), `sets`, `time` text, `volumeKg`, `reps`, `seconds`, `records`. It is
  counted inside the save loop from exactly the sets passed to a `logExercise` that SUCCEEDED (a failed
  write is not counted; chat-logged exercises were saved by the coach and are not this FINISH's).
  Volume by `volumeOfSetMaps`; reps skip cardio and distance slots. Set in the same `copyWith` as
  `detectedPRs`. REVIEW then FINISH does not save again, so it keeps the first summary. Named in
  `kNotStoredSessionFields`; `startWorkout` and `cancelWorkout` make fresh state without it.
- The third box's rule moves to a pure `headlineStatOf(volumeKg, reps, seconds)` in
  `lib/features/train/services/headline_stat.dart`, used by the receipt's `headlineStat` and by this
  screen.
- The session day is matched to a strip cell by day key (`istDateStr`), never by `DateTime ==`.
- `_buildCompleteScreen` watches `calendarWeekProvider` and `userProfileProvider` outside the
  `LayoutBuilder` callback. An empty `earlierText` leaves the `Up from` line out.
- Records: add `finishPrRecords(before, after, saved)` to `services/finish_pr_lines.dart`, returning
  `({String name, String text, String earlierText, bool isReps})` with today's filtering;
  `finishPrLines` becomes a map over it. One rule, one walk.
- Week count: `weekTrainingCounts(statuses)` -> `({done, planned})` in
  `core/utils/calendar_day_status.dart`, used by this screen (from `calendarWeekProvider`, invalidated
  by `completeWorkout`) and by the coach snapshot's `_getThisWeekWorkouts` (rule 25).
- Name: first word of the trimmed `userProfileProvider['full_name']`; empty or `User` -> no name.

## Tests

`test/contracts/first_month_finish_screen_behavioral_test.dart`, clock pinned:
- `finishPrRecords`: a raised record's name, value text, earlier text, isReps; bodyweight isReps true;
  first-ever none; `finish_pr_banner_one_rule_behavioral_test.dart` stays in the run list as the
  pin that the lines did not change.
- real `completeWorkout` on real Hive: the summary's records, sets, volume and session date; a set added
  in REVIEW and a second FINISH leave the summary unchanged.
- `weekTrainingCounts`.
- widget, real `ActiveWorkoutScreen` in the completed state: one record; two records; none (headline,
  count line, strip); week block absent when the session date is not on the strip and when that day is
  not completed; no name for `User`; the three boxes, and two boxes for a time-only session; REVIEW
  returns to the workout; no overflow at 360x640 with text scale 2.
- widget with a real `StatefulShellRoute` router: after BACK TO HOME the home screen shows, and
  switching to the Train tab shows the Train root.
Mutations, each must redden a test: large form for two records; count from planned instead of done;
week block shown without the completed check; week block shown without the strip-holds-the-date check; third box not filtered for TIME; boxes read live state
instead of the summary (the widget fixture makes the live sets differ from the summary); `go('/home')` alone.

## Records

`logs-and-completion.md` / `prs-and-suggestions.md` rule rows and `docs/sot_registry.yaml`
(`workout_completion_bookkeeping`, `exercise_personal_records`, `calendar` strip entry) updated for
the new reader and the renamed button; re-anchor the registry's cites of every edited file through the diff hunks (`completion_sheet.dart`,
`train_provider.dart`, the receipt card). Targeted runs include `finish_panel_screen_test.dart`.
