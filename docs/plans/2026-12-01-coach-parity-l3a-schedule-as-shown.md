# Landing 3a: the coach is told the schedule the app shows (OI-538, snapshot items)

Status: v5 FINAL (author, 2026-12-01; round 5 `review_r5.md`: CONVERGED, one P3 cite folded) after review rounds 1 (`review_r1.md`, on the wider v1), 2 (`review_r2.md`, on v2),
3 (`review_r3.md`, on v3: 0 P0, 1 P1, 1 P2, 2 P3; folded, marked "r3") and 4 (`review_r4.md`, on v4: every r3
fold confirmed; 0 P0, 1 P1, 2 P2, 1 P3; folded, marked "r4"). Client only; no Edge Function,
no migration, no new Hive key. Tier M (diff touches `lib/features/ai_coach/**` and `lib/features/home/**`; §4.12.8

Execution mode (decided at batch start, §4.12.7): INLINE, one worktree `coach-parity-l3a`, the author is the single writer.
loop before every review dispatch).

## 0. Scope and how it got here

v1 (ten items) was too large; it is split into 3a (this plan), 3b the numbers, 3c what the coach just did, 3d the
server. Rank progress moves to Landing 4 (rulings (e), (f) change the rank rule). Round 2 then showed two more things
this plan must NOT change:

- **The pushed `today_workout_name` stays byte-identical.** Its only reader, `morning-alert`, reads YESTERDAY's
  pushed snapshot (`morning-alert/index.ts:236-244`, [me]). Its "<name> is scheduled today." line therefore names
  the day before. Today that only prints the type word ("workout" / "rest"); a real name would make it a confident
  wrong-day claim. That is a server-job bug, so it goes to Landing 4 (server jobs). Not changing the key here means
  no server job's inputs change (r3: the pushed snapshot does gain the new keys below; no job reads them).
- **The `this_week_workouts` counts move to 3b** (round 2 finding 6). It is a number, and 3b is the numbers piece.

## 1. The rule

A snapshot key either uses the app's own function for the same thing, or is a raw fact named as one. `SB` =
`lib/features/ai_coach/services/ai_snapshot_builder.dart`. Where two app screens disagree with each other, this plan
names which one it follows and files the disagreement as an OI (app-vs-app is not this initiative's defect class).

## 2. Items

**S0. One training-day rule, extracted from Home's strip (r3 P1).**
Today [me, re-read after r3]: Home's week strip decides each day inline (`home_provider.dart:107-119`,
`CalendarWeekNotifier.build`), on the row `getScheduleForDate` returns (null for no row, a `moved` / `dropped` row,
or a demoted early-completed row):
- status `completed` -> completed;
- else NOT `PlanEngineFlags.isRestDayConsideringLogged(type)` AND status `planned` -> missed (past, not today) or
  planned;
- else type `rest` OR status `rest` -> rest;
- else -> none.

So a rest hybrid (type `workout`, status `rest`) is drawn as rest, and a row with status `pending` / `skipped` /
any other value is drawn as none.

Change:
- The enum `CalendarDayStatus` and a pure function `calendarDayStatusOf(Map? row, {required bool isPast, required
  bool isToday})` holding exactly that chain move to `lib/core/utils/calendar_day_status.dart` (core, so the coach
  feature does not import a Home file). `home_provider.dart` re-exports it, so `home_screen.dart` and existing
  imports are unchanged.
- The strip calls it (the inline chain is deleted; behaviour byte-identical, pinned by a table test over every
  status x type x past/today combination, written BEFORE the move and run on both sides of it).
- `isStripTrainingDay(status)` = status is `completed`, `planned` or `missed`. That is what the snapshot uses.
- Build step: before the move, `grep -rn` every literal of the moved block in `test/` and `docs/` (10 contract
  tests read `home_provider.dart` as source; `pause_travel_copy_week_removed_test.dart:216` names
  `CalendarDayStatus\.travel`, a repo-wide absence regex that does not depend on the file). Repoint any hit to the
  new file; never loosen.
- r4 P3: `test/contracts/training_day_predicate_wiring_test.dart`'s `sites` list gains
  `lib/core/utils/calendar_day_status.dart`, so the moved chain stays pinned to the `isRestDayConsideringLogged`
  wrapper (`home_provider.dart` stays in the list: it still calls the wrapper at :431 and :745).

**S1. A day name for today and yesterday.**
Today [me]:
- `today_workout` / `yesterday_workout` carry `type` (`schedule['type'] ?? workout_name`, SB:1275-1285), which the
  generator stamps `'workout'` / `'rest'`.
- There is no name, so the coach is told today's workout is "workout".

Change:
- Both maps gain `name` = `DaySwapCopy.titleOf(row)` (`day_swap_copy.dart:85-92`), the app's day-title function,
  already used by the snapshot's own `week_lookahead[].name`: the trimmed `workout_name`, or `Rest day` for a rest
  row (rest hybrid included), or `Workout` for a blank name.
- `name` is `null` when `getScheduleForDate` returns no row for that date (a `moved` / `dropped` row,
  `workout_schedule_read_service.dart:1042-1064`).
- `type` and `status` stay byte-identical: `completion_tile_routing.ts:84` / `requestCompletionTile.ts:38` tell the
  model to read `type` (pinned `completion_tile_routing_test.ts:53-55`).
- r3 P3: a day completed early (a future row with `status: completed`) is an S1 case, not S2: `today_workout.status`
  stays the raw stored status (byte-identical, as today). The test pins that `name` is still `titleOf(row)` for it.

Known differences from the Home Today CARD, stated, not changed:
- The card shows `RECOVERY` on a rest day (`home_screen.dart:850-854`) and upper-cases names.
- The card reads a rest hybrid as a workout (its rest test is type-only, `home_screen.dart:832`) while the strip
  and `titleOf` read it as rest. App-vs-app: filed as an OI.

**S2. This week's sessions (`current_plan_summary.weekly_sessions`).**
Today [me]:
- keyed by `type`, so every training day collapses into one entry named "workout";
- skips only uppercase `REST`;
- keeps terminal rows;
- walks `DateTime.now()` (SB:1480-1527).

Change: for each of the next 7 IST days (from `nowWall()`, today first), read the row with
`WorkoutScheduleService.instance.getScheduleForDate(date)` and keep the day when
`isStripTrainingDay(calendarDayStatusOf(row, isPast: false, isToday: date == today))` (S0). `weekly_sessions` = the
DISTINCT kept sessions, one entry per distinct `titleOf` name, in first-date order:
`{name, dates: [YYYY-MM-DD...], exercises: [{name, sets, reps}]}`. The old, unused `weight` is dropped. This keeps
the key's meaning ("the sessions of this week") and does not duplicate `week_lookahead`, which already lists every
date with its name.

r4 P1, a second writer/reader key pair (a defect today, fixed here): each exercise's `name` is read from
`ex['exercise_name'] ?? ex['name']`, the app's own read of a schedule-row exercise (`template_service.dart:347`).
Writers [me]: generated days `PlannedExercise.toMap` (`models.dart:224`, `exercise_name`, via
`workout_schedule_read_service.dart:307-308`) and template days `_normalizeExercises` (`template_service.dart:361`,
`exercise_name`). Reader today: SB:1508 `ex['name']`, so every exercise name sent from a real plan is null; the only
fixture seeds `name` (`anti_fabrication_regression_test.dart`), a shape no writer produces. The build first greps
`docs/diagnoses/` for prior `exercise_name` / `name` drift and cites or rules out recurrence in the diagnose doc,
and checks the other snapshot exercise reads (SB:792, :1053, :1334, :1713 read `exercise_name`, per round 4; the
build re-reads `_buildWorkoutSnapshotForDate`'s exercise list too).

Consequences, by the S0 rule: a rest hybrid, a `pending` / `skipped` row, a moved / dropped day and a rest day are
left out; today's completed day is kept.

Size rule (round 2 finding 3; the key is in the never-trim set):
- The build measures the WHOLE kept set (`trimSnapshotToBudget`'s keep keys together) on a heavy fixture: 6
  training days, 6 distinct sessions, 8 exercises each, long names, a hold week, a full `week_lookahead`.
- It records before and after in the plan-review record.
- If the after-total of the kept set exceeds 7,500 chars (1,000 below the 8,500 trim budget), exercises are sent
  only for the first two sessions.

**S3. `week_lookahead` names for moved / dropped days (round 1 finding 12.4).**
Today [me]: a terminal row keeps its old workout name (SB:1394-1404), while the app reads that day as empty.

Change:
- `name` is `null` for a terminal row.
- `status`, `type`, `can_swap`, `swap_block`, `week_start` byte-identical: the day-swap routing reads them.
- `'REST'` (no row) vs `'rest'` (rest row) in `type` stays (3d decides, with the prompts that read it).

**S4. Week label.**
Today: only the program week (1-12) is sent (`progress.current_week`, `current_plan_summary.week`). Home's header
shows `homeWeekSegment(holdOrdinal:, weekInPhase:)` (`hold_week_labels.dart:45`) from `weekIdentity()`
(`workout_schedule_read_service.dart:1279-1284`, through `WorkoutScheduleService.instance.weekIdentity()`).

Change:
- `progress.week_label` = Home's HEADER text, from those same calls.
- It is not the Today card's `todayCardWeekLabel(row)` (row-derived; a swapped row can differ from the header).
- The program-week keys stay (the manual's hold block reads them). The snapshot carries both numbers until 3d tells
  the coach which to use; 3d follows this landing directly.

## 3. Not in 3a; filed
- 3b (numbers, including `this_week_workouts`), 3c, 3d, Landing 4 (rank block, and morning-alert reading yesterday's
  snapshot), as section 0 says.
- OIs to file (from the worktree, `scripts/mint_oi.sh`):
  - Reports "This Week" (sliding 7 days) vs Home's strip (Mon-Sun).
  - The weight-only `is_pr` flag vs the PR list.
  - Home's Today card reading a rest hybrid as a workout while the strip reads it as rest.
  - morning-alert naming yesterday's day as today's (assigned to Landing 4, filed so it is tracked).

## 4. Readers of changed values (re-run at build)
- `today_workout.name` / `yesterday_workout.name`: new; no reader yet (3d's manual).
- `current_plan_summary.weekly_sessions`: no server reader (round 2 sweep); readers are the builder and tests.
- `week_lookahead[].name`: no server code reads it.
- `progress.week_label`: new; `snapshot_merge` replaces `progress` whole (safe).
- The pushed daily snapshot carries all of these; no server job reads them (round 2 sweep; re-run at build).
- `CalendarDayStatus` / the strip: readers `home_screen.dart` and the strip; behaviour pinned byte-identical (S0).
- `docs/snapshot_contract.yaml`: shapes of `today_workout`, `yesterday_workout`, `week_lookahead`,
  `current_plan_summary`, `progress` updated for accuracy; the stale orphan `today_workout_name` entry corrected to
  cite `message.ts:19` and to say the job reads yesterday's snapshot.
- `docs/naming_conventions.md` gains `week_label`, the session entry fields and `calendar_day_status`.
- New output maps are map literals (Gate 19).
- `lib/features/home/CLAUDE.md` names the extracted rule as the one training-day test for the strip and the coach.
- r4 P2: every `home_provider.dart` `line_range` in `docs/sot_registry.yaml` (and any `ai_snapshot_builder.dart`
  range) is recomputed from its anchor after the move, never shifted by hand; a new SoT entry `strip_training_day`
  names the function's writer-free contract (readers: the strip, the snapshot) with its behavioural test path.

## 5. Tests (each fails on today's code, except the S0 table; mutate-and-run per item)

S0 table test (`test/core/calendar_day_status_test.dart`): every status in {completed, planned, rest, pending,
skipped, moved, dropped, none} x type in {workout, rest, logged-with-flag-on, logged-with-flag-off, custom_template,
null} x {past, today, future}. The expected values are a hand-written table derived from the inline chain as quoted
in S0 (not computed by calling the function). It pins behaviour; it is not a red-first test (stated). Byte-identity
of the strip across the move is shown by that table plus every existing test that drives `calendarWeekProvider`
(the build lists them with `git grep -ln calendarWeekProvider test/` and runs them before and after the move).

One behavioural file on real Hive with the generator's row shape. Cases:
- a training day;
- a rest day;
- a rest hybrid (r3);
- a `pending`-status row (r3);
- a `logged` row with the flag both ways;
- a moved day and a dropped day;
- a day completed early (S1: raw status kept, `name` = `titleOf`) (r3);
- two days sharing one session name;
- a hold week;
- an empty week.

Assertions:
- `name` == `titleOf(row)`, or null when `getScheduleForDate` returns null (fails today: no key).
- `weekly_sessions` == the S0 rule's training days grouped by name (fails today: one "workout" entry); the hybrid
  and the pending row are absent.
- r4 P1: on a row built by the real generator (`exercise_name`, no `name`) and on a template-scheduled day,
  every `weekly_sessions[].exercises[].name` equals the row's `exercise_name` (fails today: null).
- `week_lookahead[].name` null on terminal rows (fails today: the old name).
- `week_label` == `homeWeekSegment(...)` for a plain and a hold week (fails today: no key).
- `today_workout_name`, `type`, `status`, `can_swap`, `swap_block` byte-identical to today's values (a pin that must
  stay green).

The size measurement test with the heavy fixture records the kept-set total.

No clock override is set in these tests: Home's card reads `DateTime.now()`, the strip `nowWall()`; in production
they are one instant.

Will break and be repointed, never loosened:
- `test/ai_coach/snapshot_keys_test.dart:261-262` (dedupe by name, count) and `:299` (`weight` key);
- `test/ai_coach/anti_fabrication_regression_test.dart` (r3 P2): fixtures `:59-68` move to the generator row
  (`type: 'workout'`, `status: 'planned'`, `workout_name: 'PUSH A'`, exercises keyed `exercise_name`); `:116`
  asserts `tw['type'] == 'workout'` AND `tw['name'] == 'PUSH A'` (the test's own intent, "the coach is told what
  today is", is then met for the first time); r4 P2: `:117` asserts `tw['status'] == 'planned'`; `:142` asserts
  `firstSession['name'] == 'PUSH A'` on the new shape (it needs the `planned` status: a `pending` row is not a
  training day under S0) and its exercise names equal the seeded `exercise_name` values;
- any other `PUSH A` fixture asserting the session list's old shape (the build greps `'PUSH A'` in `test/`).

The build re-runs, and expects green: `ai_snapshot_builder_only_test.dart`, `ist_now_double_shift_behavioral_test.dart`,
`ai_snapshot_week_lookahead_day_swap_writer_to_reader_test.dart`, every test importing `home_provider.dart`.

## 6. Amendment after the build (Landing 3b plan review round 1, finding 2)

The strip the user SEES is `WeeklyCalendar` (`lib/features/home/widgets/weekly_calendar.dart`), not
`calendarWeekProvider`: the widget watched the provider only to rebuild and classified each day with its own chain,
`planned` checked before `missed`. So the S0 claim "the strip and the snapshot call one rule" was false for the
visible strip (true for the streak banner, the provider's only other reader). The coach's window starts today, where
the two chains agree, so the snapshot items stand.

Change (S5): `WeeklyCalendar` draws the provider's seven days (status, today, swapped); the row is read only for the
tap callbacks and the pre-onboarding mark. Round 6 (on this amendment plus its diff) found the old widget drew every
past not-done workout as missed whatever its status, as Train's week list does, and Landing 1 relied on it; the rule
now follows Train (a past, not-today, non-rest type whose status is not `rest` is missed). Visible changes: a past
workout not done shows missed, swapped or not (the APK Test #6 design the widget's own comments describe, unreachable
before); a rest hybrid shows the rest dash (past: was missed; future: was blank). Tests: a widget test cell by cell
(red on the old widget) and a swapped-day tint test; three source pins repointed to the rule plus the widget's read;
a pin that the widget has no predicate of its own; seven new table rows. The strip now refreshes on the provider's
invalidation (18 sites, including the rollover), like the Today card.
