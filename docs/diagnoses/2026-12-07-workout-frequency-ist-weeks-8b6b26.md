---
bug_id: 8b6b26
date: 2026-12-07
batch: web-obs-frequency
tier: m_fix
status: fixed
blast_radius: feature
symptom: >
  Founder web observation 4 of 2026-12-07 (OI-644): on a Monday morning (IST) the Reports screen showed "Workout Frequency: This Week 1" and the
  "This Week" tile "Workouts 1" although no workout had been logged since Monday 00:00 IST. The bars for the weeks 2 and 3 back were labelled
  "3w ago" and "4w ago".
concept: >
  The weekly workout count of the Reports screen: days trained per IST Monday-to-Sunday week, read from the workout_log rows of the workout box.
  The reader used rolling 7-day windows and counted rows, while every other weekly surface of the app uses IST Monday-to-Sunday weeks.
sot_registry_entry: hive_field_name_wlog
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "markCompleted (key wlog_<IST date>, type workout_log, date); unchanged", line: 700 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreWorkoutLogs (key wlog_<date>); unchanged", line: 1027 }
readers:
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "getWeeklyWorkoutCounts -> weeklyTrainedDayCounts (the fixed reader)", line: 1039 }
  - { file: lib/features/profile/screens/reports_screen.dart, method_or_widget: "_buildWeeklySummary (This Week tile) and _buildWorkoutFrequency (four bars, labels)", line: 544 }
hive_key_prefix: wlog_
hive_key_formula: "'wlog_${istDateStr(date)}' (WorkoutWriteService.wlogKey); read by value, not by key"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: workout_logs (not read by this reader)
cloud_columns: "none; workout_logs.date is NOT NULL since migration 064, so the restore's logged_at fallback cannot run on a cloud row"
contract_test_path: test/contracts/weekly_workout_counts_ist_test.dart
related_bugs: [c2e8b4, e7a2c4]
recurrence: >
  Recurrence on one reader: the third defect of getWeeklyWorkoutCounts. c2e8b4 (2026-06-09) repointed the "This Week" tile from the lifetime total
  to this reader; e7a2c4 (2026-06-12) moved its anchor from the device clock to the IST date, and its code review accepted the rolling window in a
  comment ("a workout exactly 7 days ago is last week, intentional"). Neither touched the week boundary. Same class as OI-390 (a weekly surface that
  does not use the IST Monday-to-Sunday week, istWeekMondayOf). The known-good fix of that class is applied: Monday-to-Monday arithmetic on UTC
  calendar days. Bug class 2.196 added to the debugging skill.
ist_handling:
  - { file: lib/features/train/repositories/workout_repository.dart, line: 1047, fn: "istTodayStr (seam-aware IST today) feeds weeklyTrainedDayCounts" }
cross_account_guard: "n/a: the reader goes through the user-scoped workout box of the open session, as before."
provider_invalidations: "None added: the Reports screen calls the repository in its build, as before."
telemetry_op_types: "None."
forbidden_patterns_checked: >
  No DateTime.now() in the rule (the IST date string comes from istTodayStr); no device-zone arithmetic (DateTime.utc on the date parts only); no raw
  Hive read from a widget; no Hive key, sync, provider or server change.
proposed_fix: >
  Plan docs/plans/web-obs-workout-frequency-weeks.md (two context-blind review rounds, both converged; founder decision W4: IST Monday-to-Sunday
  weeks, counting DAYS trained). A pure top-level function weeklyTrainedDayCounts(todayIst, logDates): the Monday of today and of each row's day by
  UTC calendar arithmetic, the whole number of weeks between the two Mondays, one SET of normalised days per week (0..3), a day after today or an
  unreadable date counted nowhere. getWeeklyWorkoutCounts collects the date of every workout_log row and calls it; _dayUtc went with the old body. The
  bar labels are This Week / Last Week / 2w ago / 3w ago.
  THE FOUNDER'S QUESTION (can one day hold two workout logs?): no, by key. The live writer and the restore both write wlog_<IST date>, one row per
  IST day; a second session on the same day updates that row. The only per-instant key (WorkoutRepository.saveWorkoutLog, wlog_<epoch ms>) has no
  caller in lib/ since the A-13 refactor; a row it wrote on an old device can still sit beside the day's row, and counting days makes it count once
  (a test seeds exactly that pair). A rest day completed through the coach writes no workout log (decideCoachDay returns rest, notCountable).
regression_test_planned: >
  test/contracts/weekly_workout_counts_ist_test.dart (rewritten: 8 pure cases incl. the founder case [0, 1, 0, 0], the week boundaries, a day after
  today, a full Monday-to-Sunday week, duplicate days in two stored spellings, unreadable dates, a date that is not a real day, a year boundary; 2
  cases through real Hive and the clock seam: Sunday 23:59 IST to Monday 00:00 IST, and a legacy double row with a row of another type);
  test/contracts/reports_this_week_count_test.dart (+1 source pin for the label, presence only).
  MUTATION PROOF (rule 21, self-attested; each mutant applied once by exact-text replacement that asserts one match, both test files run, the file
  restored): 6 mutants, all red, none a compile error (each run reported passing tests beside the red ones). The old rule (days-ago / 7): 4 red. Rows
  instead of days: 3. The future-day guard removed: 1. The label back to i + 1: 1. The type filter removed: 1. The upper week bound at 2: 1.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the reader and the two Reports call sites; whole-project flutter analyze clean; 6 mutants red." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key added or changed; the Hive cases of weekly_workout_counts_ist_test.dart read real wlog rows through the open session." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "workout_logs.date is NOT NULL (migration 064_fix_partial_unique_arbiter.sql), read in the repo; no schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored value changes; the reader is local." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "no Edge Function reads this count (grep of supabase/functions for the reader and the labels: none)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the number is shown on the Reports screen only; docs/architecture/coach-one-rule.md has no row for it." }
impact_analysis: >
  Visible changes on Reports. "This Week" is 0 on Monday until the first workout of the week (it was the count of the last seven days). The four bars
  are calendar weeks: this week so far, then three full weeks; a bar can never exceed 7. The two oldest bars read "2w ago" and "3w ago". The tile's
  label stays "Workouts": one workout log per IST day. Not changed: the Weekly Report sparkline (a last-7-days day strip by design), the coach's own
  week counts, adherence and history readers. Rollback: revert the commit; no data to undo.
---

# Workout Frequency by IST Monday-to-Sunday weeks (OI-644)

## Writer / reader map

Writers (unchanged): `WorkoutWriteService.markCompleted` and `_restoreWorkoutLogs` write one `wlog_<IST date>` row per day with
`type: 'workout_log'` and `date`. Reader with the defect: `WorkoutRepository.getWeeklyWorkoutCounts`; its two call sites are the Reports "This
Week" tile and the Workout Frequency bars.

## The rule

`weeklyTrainedDayCounts(todayIst, logDates)`: index 0 is the IST Monday-to-Sunday week that holds today, 1 to 3 the three weeks before. A day
counts once however many rows carry it. A day after today, and a date that does not start with `YYYY-MM-DD`, count nowhere.

## What the reviews found

Round 1 verified every code claim and the rule at each boundary; five small notes, all folded (the reader's own doc block, the normalised day key,
the clock recipe, the registry note, the restore fallback). Round 2 worked eight inputs by hand and asked for the future-day guard on the
normalised day, a duplicate day in two stored spellings, and the rest-day path to be traced. The restore fallback (a UTC date when a cloud row has
no `date`) was checked instead of filed: the cloud column is NOT NULL, so it cannot run.
