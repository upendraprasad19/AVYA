---
bug_id: 5b8e3d
date: 2026-12-01
batch: coach-parity-l3a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by
  a user. The coach's snapshot told the model a different schedule from the
  one the app shows. (1) Today's and yesterday's workout had no name: the
  only field was the row's type, which the plan generator stamps `workout`,
  so the coach was told today's workout is "workout". (2) This week's plan
  (`current_plan_summary.weekly_sessions`) was keyed by that type, so every
  training day collapsed into ONE entry named "workout"; it kept moved and
  dropped days, which the app reads as empty; and every exercise name in it
  was null, because it read `name` from a planned exercise while both
  schedule writers store `exercise_name`. (3) The 7-day lookahead kept the old
  workout name on a moved or dropped day. (4) The snapshot sent only the
  program week (1-12) while Home's header shows the week in the phase, or
  `HOLDING · Hn` in a hold week.
concept: >
  A second derivation of what the app already decides, plus a field-name
  writer/reader pair that never matched. The snapshot computed its own
  "training day" (type != 'REST', terminal rows kept) and its own day label
  (the type), instead of the app's: Home's strip rule on the row
  `getScheduleForDate` returns, and the app's day title
  `DaySwapCopy.titleOf`. Separately, the plan summary read a planned
  exercise's name from `name`, a key no schedule writer produces.
sot_registry_entry: >
  strip_training_day (new: the strip rule `calendarDayStatusOf` /
  `isStripTrainingDay`, read by Home's week strip and the coach snapshot).
  ai_snapshot_building: the snapshot's schedule keys now cite the app rules
  they reuse. Every line range of a moved file is recomputed from its anchor.
writers:
  - { file: lib/shared/repositories/plan_engine/models.dart, method: "PlannedExercise.toMap — a generated day's exercise carries 'exercise_name' (written into schedule_<date> by workout_schedule_read_service.dart:307-308)", line: 222 }
  - { file: lib/core/services/template_service.dart, method: "_normalizeExercises — a template day's exercise carries 'exercise_name'", line: 361 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "getScheduleForDate — the display read: null for a moved / dropped row, an early-completed row demoted to planned", line: 1059 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getCurrentPlanSummary — weekly_sessions (was: keyed by type, DateTime.now() days, ex['name'])", line: 1523 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_buildWorkoutSnapshotForDate — today_workout / yesterday_workout gain name", line: 1256 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getWeekLookahead — no name for a moved / dropped day", line: 1377 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext progress.week_label via _homeWeekLabel", line: 199 }
  - { file: lib/core/utils/calendar_day_status.dart, method: "calendarDayStatusOf / isStripTrainingDay — the strip rule, moved here from home_provider.dart:107-119 at dde913c7", line: 42 }
  - { file: lib/features/home/providers/home_provider.dart, method: "CalendarWeekNotifier.build — calls calendarDayStatusOf (behaviour unchanged)", line: 95 }
  - { file: lib/features/home/widgets/weekly_calendar.dart, method: "WeeklyCalendar.build — the VISIBLE strip; re-derived each day itself (planned checked before missed); now draws calendarWeekProvider's status (amendment)", line: 30 }
hive_key_prefix: schedule_
hive_key_formula: "schedule_<YYYY-MM-DD> (formatDateKey / istDateStr of the IST day), unchanged."
sync_methods: none changed (the pushed daily snapshot spreads buildAiContext and so carries the new keys; no server job reads them).
restore_methods: none changed.
cloud_table: user_daily_snapshots.snapshot_json (carries the snapshot; no column change). No other table.
cloud_columns: none changed.
contract_test_path: test/contracts/coach_snapshot_schedule_as_shown_behavioral_test.dart
related_bugs: [7c2a8b, 524d12, d6b9c7]
recurrence: >
  The exercise-name half is the known writer/reader field-name class (CLAUDE.md
  §4.1; 7c2a8b, a restore that read a dead `exercise_name` column, is the
  nearest prior instance, the opposite direction of the same pair). The
  known-good fix is applied: read the writers' key, as the template service's
  own reader does (`m['exercise_name'] ?? m['name']`). The rest is not a
  recurrence of a fixed bug: no earlier diagnose covers the snapshot's plan
  summary. It is the initiative's class ("a coach value must use the app's own
  rule"); d6b9c7 is the decided precedent that moved / dropped rows are absent
  for every display reader.
ist_handling: >
  The plan summary now walks the next 7 IST days from nowWall() (was
  DateTime.now(), which ignored the dev / year-sim clock); the lookahead
  already did. today_workout / yesterday_workout keep their DateTime.now()
  dates (unchanged). week_label reads weekIdentity(), which reads nowWall().
cross_account_guard: >
  Unchanged. Every read goes through the user-scoped workoutBox via
  WorkoutScheduleService / the snapshot's existing box handle.
provider_invalidations: >
  None. CalendarWeekNotifier returns the same values; the snapshot is built
  per request.
telemetry_op_types: none added.
forbidden_patterns_checked: >
  New output maps are map literals (Gate 19). No widget reads Hive. No kill
  switch: the old values are the defect (a null exercise name, one "workout"
  entry), and a revert is the rollback; the server keys the prompts read
  (`today_workout.type`, `status`, `today_workout_name`, the lookahead's
  `type` / `status` / `can_swap` / `swap_block` / `week_start`) are
  byte-identical and pinned.
proposed_fix: >
  S0: the strip's inline rule moves to lib/core/utils/calendar_day_status.dart
  (`calendarDayStatusOf`, `isStripTrainingDay`), home_provider re-exports it
  and calls it. S1: today_workout / yesterday_workout gain `name` =
  `DaySwapCopy.titleOf(row)`, null for a moved / dropped row. S2:
  weekly_sessions = the distinct sessions of the next 7 IST days the strip
  draws as training, `{name, dates, exercises: [{name, sets, reps}]}`, the
  exercise name read from `exercise_name`. S3: the lookahead's `name` is null
  for a moved / dropped day. S4: progress.week_label = Home's header text.
  `trimKeepKeys` is exposed (@visibleForTesting) so the size test measures
  exactly what the trimmer keeps.
regression_test_planned: >
  test/contracts/coach_snapshot_schedule_as_shown_behavioral_test.dart (new;
  real Hive, rows from upsertScheduled with PlannedExercise.toMap and from
  TemplateService.assignTemplateToDate, the real holdWeek writer for the hold
  case), test/core/calendar_day_status_test.dart (new; hand-written table,
  pins the strip rule across the move). Repointed, none loosened:
  test/ai_coach/snapshot_keys_test.dart (generator row shape; one entry per
  name WITH its dates; the exercise keys exactly name/sets/reps),
  test/ai_coach/anti_fabrication_regression_test.dart (generator row; asserts
  `name`, `type: workout`, `status: planned` and the exercise name),
  test/contracts/training_day_predicate_wiring_test.dart (the new file joins
  the sites list). MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "ai_snapshot_builder.dart, calendar_day_status.dart (new), home_provider.dart; flutter analyze --no-fatal-infos on the whole project: see the plan-review record." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only. The behavioural test writes schedule_<date> rows through the real writers and reads the snapshot built from them." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No table or column touched." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "user_daily_snapshots rows gain keys at the next push; no server job reads them (git grep of every new key over supabase/functions, tests excluded: no hits)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed. ai-proxy receives the snapshot as data; its prompts read today_workout.type, which is unchanged (completion_tile_routing.ts:84, requestCompletionTile.ts:38)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "morning-alert reads today_workout_name from yesterday's pushed snapshot (morning-alert/index.ts:236-244, message.ts:19,73-74): kept byte-identical and pinned; the wrong-day reading is filed for Landing 4." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The snapshot body ai-proxy receives gains keys and reshapes weekly_sessions; the heavy fixture's never-trimmed keys measure 7,308 chars (rule: under 7,500; trim budget 8,500; server cap 10,000)." }
impact_analysis: >
  Platform tier (scripts/blast_radius_from_diff.dart over the changed paths).
---

# 5b8e3d: the coach is told the schedule the app shows

## What was wrong

`_getCurrentPlanSummary` (`ai_snapshot_builder.dart`, before this fix at
SB:1480-1527 on dde913c7) keyed each day by `schedule['type']`. The generator
stamps `type: 'workout'` on every training day, so a 4-day plan became one
session named "workout", carrying the exercises of whichever day came first.
It kept `moved` / `dropped` rows, skipped only an uppercase `REST` (the writer
writes lowercase `rest`), walked `DateTime.now()` days, and built each
exercise as `{name: ex['name'], ...}`. Both writers of a schedule row's
exercises store `exercise_name` (`PlannedExercise.toMap`, models.dart:222;
`TemplateService._normalizeExercises`, template_service.dart:361), so every
exercise name the coach received was null. The test fixtures seeded
`type: 'PUSH A'` and `name`, a shape no writer produces, which is why the
tests were green.

`today_workout` / `yesterday_workout` carried only `type` and `status`, and
the lookahead named a moved day by its old workout.

## The rule applied

A snapshot key uses the app's own function for the same thing (founder rule
2026-11-30). The training-day test is Home's week strip, the one place the
app draws a day as training or not; it was inline in `CalendarWeekNotifier`,
so it moved to `lib/core/utils/calendar_day_status.dart` and both the strip
and the snapshot call it. The day's name is `DaySwapCopy.titleOf`, the app's
day-title function, which the lookahead already used.

Known app-vs-app differences, stated and filed (not this initiative's defect
class): Home's Today card reads a rest hybrid as a workout (type-only test,
home_screen.dart:832) while the strip and `titleOf` read it as rest; Reports
"This Week" is a sliding 7 days while the strip is Mon-Sun.

A finding during the build: a rest hybrid is `status: rest`, a workout type
AND no exercises (`DaySwapRules.isRestHybrid`, day_swap_rules.dart:197-203). A
row with `status: rest` that still holds exercises is the documented
ambiguous shape: the strip draws it as rest (status), `titleOf` names it as
its workout. The behavioural test uses the real hybrid shape; the ambiguous
row is left as every reader leaves it.

## Mutations (rule 21)

17 mutants (16 + c17 below), each applied once (marker count 1, confirmed), each run against the named tests, the file restored
after each; all 16 reddened at least one test. A compile error was never counted (the runner's "compile_error"
flag is a text heuristic; every run below executed its tests).

| # | Mutant | Tests red |
|---|---|---|
| c01 | S1: a moved / dropped day still named | 1 |
| c02 | S1: no `name` key | 3 |
| c03 | S2: exercise name read from `name` only (the old key) | 3 |
| c04 | S2: the strip rule bypassed (any row kept) | 2 |
| c05 | S2: one date per session | 2 |
| c06 | S2: sessions keyed by `type`, not the day title | 5 |
| c07 | S3: a moved / dropped lookahead day still named | 1 |
| c08 | S4: the hold ordinal ignored | 1 |
| c09 | S4: no `week_label` key | 2 |
| c10 | S0: the rest branch needs type AND status | 5 |
| c11 | S0: missed ignores isToday | 1 |
| c12 | S0: completed not checked first | 3 |
| c13 | S0: missed is not a training day | 1 |
| c14 | S0: the logged flag ignored (inline ternary) | 3 |
| c15 | the strip passes isPast: false | 1 |
| c16 | the strip reads no row | 1 |

c15 and c16 first SURVIVED: no existing test read what the strip draws (248 tests across the six files that build
`calendarWeekProvider` stayed green). `test/contracts/home_strip_day_status_behavioral_test.dart` was written for
that and both went red on the re-run.

After the mutation run, Gate 19 (`check_hive_map_field_drift.dart`) read the grouping map's literal `['dates']` as
a field of `exlog_*` / `nlog_*` / `wlog_*` maps (a heuristic match; the map is local). The grouping now holds each
session's date list by name (`sessionDates`) instead of indexing the entry, no allowlist added. c17 re-proves it:
the repeat-date append removed (marker count 1), 1 test red; the file restored byte-identical.

Size, measured on the plan's heavy week (6 training days, 6 distinct sessions, 8 exercises each, long names, a
full lookahead): the never-trimmed keys were 3,376 chars before (one "workout" entry with null names) and are
7,308 after; `weekly_sessions` alone is 4,405. The plan's rule (above 7,500 the exercises go to the first two
sessions) is not reached; the trim budget is 8,500 and the server cap 10,000.

## Amendment: the strip the user sees (found by the Landing 3b plan review, round 1)

The first build of this landing said "Home's week strip draws each day through `calendarDayStatusOf`". That was
true of `calendarWeekProvider`, which feeds only the streak-warning banner (`home_screen.dart`, the banner block).
The strip the user sees is `WeeklyCalendar` (`lib/features/home/widgets/weekly_calendar.dart`). It watched the
provider only to rebuild and derived each day again with its own chain: `isPlanned = training && status ==
'planned'` was checked BEFORE `isMissed = past && !completed && training`. Live rows carry only `planned`,
`completed` and `rest`, and a past workout that was never done keeps `planned`, so the strip's red "missed" mark
(the APK Test #6 design, still described in the widget's own comments) could never appear for a real plan. A past
rest hybrid (workout type, status `rest`) was drawn as missed, and a future one with no mark at all. The registry
already said so (concept for `isRestDayConsideringLogged`: "it does NOT render the visible calendar strip; that is
weekly_calendar.dart"); five plan rounds and the build missed it.

The coach's own output was not affected: its window starts today, and for today and later days the two chains agree
(a missed day needs a past date). The defect was the app's: two rules for one strip.

Fix: the widget draws the provider's seven `CalendarDayData` (status, today, swapped) and reads the row only for the
tap callbacks and the pre-onboarding mark. Review round 6 (amendment plus diff) showed the old widget drew ANY past,
not-done workout as missed whatever its status (`paused`, `pending`, `skipped`), as Train's week list does
(`week_rows.dart`: past, not done, not rest = missed), and that Landing 1 relied on it for leftover `paused` rows;
the shared rule drew those as none. The rule now follows Train: completed; else a past (not today) non-rest type
whose status is not `rest` is missed, whatever the status; else non-rest `planned` is planned; else rest; else
none. Visible changes on the strip, each now what the shared rule says: (1) a past workout not done shows missed
(also on a swapped day: the missed tint, the swap glyph still wins the indicator); (2) a past rest hybrid shows the
rest dash (was missed); (3) a future rest hybrid shows the rest dash (was blank). Nothing else changes (round 6 cell
table). The banner (the provider's other reader) now also counts a past `pending` / `skipped` day as not done, as
the strip draws it. Two behaviour notes, stated not changed: the strip now reads the provider's cached state, so it
refreshes when `calendarWeekProvider` is invalidated (18 call sites, including the day rollover) rather than on any
parent rebuild, the same exposure the Today card has to ref-less writers (OI-294 / OI-295); and in the sign-out
window (`<anon>` token) the provider returns no days, so the strip draws no cells instead of throwing on a raw box
read.

Test `test/widgets/weekly_calendar_one_rule_test.dart` pumps the real widget over rows written by
`upsertScheduled` with the test clock on a Friday, one assertion per cell, plus a past swapped day (background
colour and glyph). Run against the widget as it was (`git show HEAD:`): red at the Monday "missed" assertion and at
the swapped day's tint; the past `paused` cell is a control (missed in both). Repointed, not loosened (each now pins
both halves: the sentinel in the rule and the widget reading the classified status):
`today_card_vs_calendar_strip_same_source_test` contract 1, `logout_login_round_trip_test` T4, and
`training_day_predicate_wiring_test` (the widget left the call-site list; a new test pins that it has no predicate of
its own and watches the provider). The rule's table test gained seven rows (past skipped / pending / paused / no
status -> missed, today pending -> none, past rest hybrid -> rest, past logged with the flag off -> none).

| # | Mutant (widget) | Tests red |
|---|---|---|
| w1 | missed never drawn | 1 |
| w2 | rest read from the row's type again | 1 |
| w3 | missed drawn as planned | 1 |
| w4 | completed never drawn | 1 |
| r1 | rule: missed only for `planned` (the first build's rule) | 5 |
| r2 | rule: a past rest hybrid counted missed | 2 |

Each applied once (marker count 1), the file restored byte-identical (`cmp`). r1 and r2 run against the table test and the widget test. 286 tests across the 13 files that
touch the strip, its provider or the Home screen pass.


## B-pass (PR #375, review `docs/reviews/coach-parity-l3a-bpass.md`)

Three context-blind seats, no P0 / P1. One product change: `weekly_sessions` grouped by title alone, so two days
titled alike with different exercises (two templates both named "Upper") became one session carrying the first
day's list. A session is now one distinct day: the same title AND the same exercise list. Seven survivors of the
seats' mutants were closed with tests (a dropped day today and yesterday; the week on a fixed app clock; the legacy
`name` fallback; the same-title split; the strip's joined-later dot, today's and a future planned dumbbell, and the
row a tap hands to the day sheet). Each mutant re-run after the folds: all seven red.

Delta seat on the fold commit 6dad1086: no P0 / P1; five mutants of its own (title-only key, title-and-count key, the
`name` fallback, the joined-later dot, the tap payload) all red. One P2 closed with a test: the same title and lift
with a different prescription stays two sessions (a key of title and exercise names only reddens it).
