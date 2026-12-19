# Unit B: Workout Frequency by IST Monday to Sunday weeks, days trained (OI-644)

Board: `docs/plans/web-observations-2026-12-07.md` (observation 4, founder decision W4).
Tier: **M** (two product files under `lib/features/train` and `lib/features/profile`, under
100 lines, but the third defect on one reader, so the recurrence rule takes it out of S).
Blast radius by `scripts/blast_radius_from_diff.dart` on the two files: `feature`.
Execution: inline, worktree `web-obs-frequency`, one pull request.

## 1. Symptom

On Monday 2026-12-07 (IST) the Reports screen showed "Workout Frequency: This Week 1" and the
"This Week" tile "Workouts 1" with no workout logged since Monday 00:00 IST.

## 2. Writer and reader

- **Writers** of the rows (SoT registry concept with reader `getWeeklyWorkoutCounts`,
  `docs/sot_registry.yaml` about line 3040): `WorkoutWriteService.markCompleted`
  (`lib/core/services/workout_write_service.dart`, key `wlog_<IST date>`, fields
  `type: 'workout_log'`, `date`), `_restoreWorkoutLogs` (`lib/core/services/sync/sync_workout.dart`,
  key `wlog_<date>`), `wlog_type_backfill_migrator.dart`. Unchanged by this unit.
- **Reader with the defect:** `WorkoutRepository.getWeeklyWorkoutCounts`
  (`lib/features/train/repositories/workout_repository.dart:1040-1073`): for every
  `workout_log` row it takes `daysAgo = today - date` (IST days) and adds ONE PER ROW to
  bucket 0 for 0..6, 1 for 7..13, 2 for 14..20, 3 for 21..27. On a Monday a workout from the
  previous Tuesday to Sunday is "this week".
- **Readers of the reader:** `reports_screen.dart:544` (`_buildWeeklySummary`, the "This Week"
  tile "Workouts") and `:599` (`_buildWorkoutFrequency`, four bars). No other caller in `lib/`
  (the other four hits of the name are comments).
- **Second defect in the same card (found while reading):** the bar labels are
  `i == 0 ? 'This Week' : i == 1 ? 'Last Week' : '${i + 1}w ago'`, so the weeks 2 and 3 back
  read "3w ago" and "4w ago".

## 3. Bug history (CLAUDE.md 4.1.5)

- `c2e8b4` (2026-06-09): the tile showed the lifetime total; repointed to this reader.
- `e7a2c4` (2026-06-12): the reader anchored on the device clock; moved to the IST date. Its
  code review accepted the rolling window in a comment ("a workout exactly 7 days ago is 'last
  week', intentional").
- Neither changed the week boundary. This is the same reader's third defect and the same class
  as OI-390 (a weekly surface that does not use `istWeekMondayOf`). The diagnose doc uses the
  FULL template, with `related_bugs: [c2e8b4, e7a2c4]` and `recurrence:` filled.

## 4. Can one IST day hold two workout logs? (the founder's question)

No, by key: the live writer and the restore both write `wlog_<IST date>`, one row per IST day;
a second session on the same day updates that row (`workout_write_service.dart` header lines
24-34 and the comments at about 270 and 641). The only writer of a per-instant key
(`WorkoutRepository.saveWorkoutLog`, `wlog_<epoch ms>`, `workout_repository.dart:766`) has no
caller in `lib/` (dead since the A-13 refactor); rows it wrote before that can still sit in an
old device's box. So "days trained" and "rows" agree for today's writers, and counting DAYS
(decision W4) is also what makes a legacy double row count once. The Weekly Report sparkline
already dedupes by date for the same reason (`weekly_report_data_provider.dart:107-119`).

## 5. Fix

### 5.1 A pure rule

In `workout_repository.dart`, top level, next to the other week helpers:

```dart
/// Days trained in each of the last four IST Monday-to-Sunday weeks.
/// Index 0 = the week that holds [todayIst], 1 = the week before, ... 3.
/// A day counts once however many rows carry it; a day after [todayIst] and a
/// date that does not start with YYYY-MM-DD count nowhere.
@visibleForTesting
List<int> weeklyTrainedDayCounts(String todayIst, Iterable<String?> logDates)
```

- `thisMonday = istWeekMondayOf(todayIst)`; null gives `[0, 0, 0, 0]`.
- For each date: the first ten characters are the day key; `monday = istWeekMondayOf(date)`
  (null: skip); skip when the day key sorts after `todayIst`'s first ten characters (both are
  zero-padded `YYYY-MM-DD`, so string order is date order; and again when the NORMALISED day
  is after today's, review 2: a stored `2026-02-31` on 1 March); `weeksAgo` = the whole number of
  weeks between the two Mondays (UTC calendar days, divided by 7; both are Mondays, so the
  division is exact); 0..3 adds the day to that week's SET. The set holds the NORMALISED day
  (`DateTime.utc(y, m, d)` of the three matched numbers), so a stored `2026-02-31` and
  `2026-03-03` are one day (review 1; no writer produces the first, the rule is total anyway).
- The result is the four set sizes.

`getWeeklyWorkoutCounts()` becomes: collect `date` of every `type == 'workout_log'` row of the
workout box (the same filter as today) and return
`weeklyTrainedDayCounts(istTodayStr(), dates)`. `_dayUtc` stays if another member uses it,
else it goes with the old body.

### 5.2 Reports

- `_buildWorkoutFrequency` labels: `This Week`, `Last Week`, `2w ago`, `3w ago`
  (`'${i}w ago'`).
- The "This Week" tile keeps the label `Workouts`: one workout log per day, so the number is
  the same thing the user did. No copy change.
- The comments that describe the old rule are rewritten: the reader's own doc block
  (`workout_repository.dart:1028-1037`: "last 4 weeks", "sliding 7-day windows") and
  `reports_screen.dart:541-543` ("4-week rolling window").

No provider, no Hive key, no sync, no server change. Nothing on the server states this number
(checked: `docs/architecture/coach-one-rule.md` has no row for a per-week workout count from
this reader; the coach's own week counts come from `ai_snapshot_builder.dart` and
`calendar_day_status.dart`, which this unit does not touch).

## 6. What changes for the user

- On Monday morning "This Week" is 0 until the first workout of the week.
- The four bars are calendar weeks: this week so far, then three full weeks.
- A week can never read more than 7.

## 7. Tests

Rewrite `test/contracts/weekly_workout_counts_ist_test.dart` (its `setUp` clock moves from a
Friday to the instant each case names; its two tests pin the rolling
window and must change with the meaning; the clock seam test stays in the new shape):

1. Pure table for `weeklyTrainedDayCounts`, today = Monday 2026-12-07: Sunday 2026-12-06 is
   week 1 (the founder's case: `[0, 1, 0, 0]`); Monday 2026-12-07 is week 0; Monday 2026-11-16
   is week 3; Sunday 2026-11-15 is in no week; a day after today in the same week
   (2026-12-08) counts nowhere.
2. Today = Sunday 2026-12-13: Monday 2026-12-07 through Sunday 2026-12-13 are all week 0 (7).
3. Two rows with the same date count once; a `null`, `''` and `'garbage'` date count nowhere;
   a date with a time suffix (`2026-12-07T10:00:00`) counts as its day, and once together
   with a plain `2026-12-07`; `2026-02-31` with today `2026-03-01` counts nowhere.
4. A year boundary: today = Friday 2027-01-01, Monday 2026-12-28 is week 0, Sunday 2026-12-27
   week 1.
5. Through real Hive and the clock seam (`setTestClockTo`): at Sunday 23:59 IST a row dated
   that Sunday is week 0; one minute later (Monday 00:00 IST) the same row is week 1 and
   week 0 is 0 (the clock is set as the file's `setUp` does today: `setTestClockTo` with the
   UTC instant, 18:29Z and 18:30Z of the Sunday). Rows of another `type` are ignored. A legacy `wlog_<epoch ms>` row sharing a
   date with a `wlog_<date>` row counts once.
6. Source pin (presence only) in `test/contracts/reports_this_week_count_test.dart`: the
   label expression is `'${i}w ago'` and `'${i + 1}w ago'` is gone.

Existing tests that keep passing unchanged: `markcompleted_wlog_counted_test.dart` (a
completion today is `counts[0] == 1`), `orphan_completion_synthesizes_wlog_test.dart`
(source grep), `reports_this_week_count_test.dart` (the existing pins).

Mutations (rule 21), each run and counted: (a) `weeksAgo` from days-ago / 7 instead of
Monday-to-Monday (the old rule); (b) a list instead of a set (rows, not days); (c) the
future-day guard removed; (d) the label back to `i + 1`.

## 8. Documents

- Diagnose doc `docs/diagnoses/2026-12-07-workout-frequency-ist-weeks-<id>.md` (full
  template; the id is grepped for a collision first), `touched_layers_checked`: tier 1 fixed,
  tier 2 verified by the Hive test, the rest not applicable.
- `docs/sot_registry.yaml`: the reader keeps `semantic: count` and gains a note (days trained
  per IST Monday to Sunday week).
- No nested CLAUDE.md describes this count or the labels (review 1 grepped both); none changes.
- `docs/audit/open_issues.md`: OI-644 closed and archived; the board row updated.
- Skill self-evolution: the debugging bug-class list gets "a weekly surface built on days-ago
  buckets instead of `istWeekMondayOf`" if no class covers it.

## 9. Out of scope, and why

- The Weekly Report sparkline (`weeklyReportDataProvider`) is a last-7-days daily series by
  design (a day-by-day strip), not a week count.
- The coach's week counts: separate readers; no difference to this reader is claimed here.
- Review 1 pointed at `_restoreWorkoutLogs` (`sync_workout.dart:1027-1031`): when a cloud row
  has no `date` it falls back to the first ten characters of `logged_at`, a UTC date. Checked
  and verified clean, so no open issue: `workout_logs.date` is NOT NULL since migration 064
  (`064_fix_partial_unique_arbiter.sql`, backfill then `SET NOT NULL`), and every push writes
  `date`. The fallback cannot run on a cloud row.
- A rest day completed through the coach writes no workout log (`decideCoachDay` returns
  `rest`, outcome `notCountable`, `coach_day_completion.dart:78` and `:295`), so a rest day is
  not a day trained.
- The other readers of `type == 'workout_log'` rows in the repository (adherence, history)
  count per row or per window by their own rules and do not call this reader; unchanged.

## 10. Review rounds

- Round 1 (one context-blind seat, 2026-12-07): every claim of sections 2 to 4 verified; the
  rule correct at each boundary; no missing reader or test; five P3, all folded above (the
  reader's doc block named, the normalised day key, the restore fallback filed, the clock
  recipe, the registry note). Verdict: converged.
- Round 2 (one fresh seat on the post-round-1 plan): eight inputs worked by hand, all as a
  user would expect; no P0 / P1. Two P2 folded: the test file's `setUp` clock (a Friday) is
  replaced per case; the restore fallback was checked instead of filed (unreachable: the cloud
  column is NOT NULL). P3 folded: the future guard also on the normalised day, the rest-day
  path traced (no workout log), the other row readers named, a duplicate day in two stored
  shapes added to test 3. Verdict: converged. Both rounds read the code; nothing was run.
