---
branch: coach-parity-l3a
plan: docs/plans/2026-12-01-coach-parity-l3a-schedule-as-shown.md
blast_radius: account
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3a-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3a: the coach is told the schedule as the app shows it (OI-538, OI-536)

- **Scope of this merge:** the coach snapshot's schedule keys use the app's own rules. Today's / yesterday's /
  lookahead day carries the day's title (`DaySwapCopy.titleOf`), and none for a moved or dropped day. This week's
  plan (`current_plan_summary.weekly_sessions`) is the next 7 days that Home's week strip draws as training days,
  one entry per distinct day (title and exercise list; the B-pass split two same-titled days with different
  exercises), with the real exercise names (`exercise_name`, the key both schedule writers store). The
  snapshot gains `progress.week_label`, Home's header text (`homeWeekSegment` over `weekIdentity()`, including
  `HOLDING · Hn`). The strip's day-status chain moves out of `home_provider.dart` into one pure function,
  `calendarDayStatusOf` (`lib/core/utils/calendar_day_status.dart`), which the strip and the snapshot both call.
  Client only: no Edge Function, no migration, no deploy.
- **Not in this merge:** Landing 3b (the numbers, including `this_week_workouts`), 3c (what the coach just did), 3d
  (the server manual and tool descriptions), Landing 4 (rank block, server jobs). The pushed `today_workout_name`
  stays byte-identical on purpose: its only reader, `morning-alert`, reads YESTERDAY's snapshot (filed OI-550,
  assigned to Landing 4).
- **Found and filed (app-vs-app disagreements, outside this initiative's defect class, plan section 1):** OI-547
  (Reports' sliding-7-day "This Week" vs Home's Monday-Sunday strip), OI-548 (the weight-only `is_pr` flag vs the
  per-logging-type PR list), OI-549 (Home's Today card reads a rest hybrid as a workout), OI-550 (above).
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** `account`, measured with `scripts/blast_radius_from_diff.dart` over the 23 changed paths (plus the B-pass review file). The
  B-pass is run regardless (section 4.3).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 5 context-blind Sonnet rounds, each on the plan after the previous round's folds.
  - Round 1 (v1, ten items): NOT converged, 7 P1. The plan was too large; it was split into 3a / 3b / 3c / 3d and
    rank progress moved to Landing 4.
  - Round 2 (v2): NOT converged, 2 P1. `morning-alert` reads yesterday's pushed snapshot, so a real name in
    `today_workout_name` would be the wrong day's name (the key was frozen, OI-550); "Home's expression" was not one
    function the snapshot could call.
  - Round 3 (v3): NOT converged, 1 P1. Home's strip is a status-driven chain, not "a row with a non-rest type"; a
    rest hybrid and a `pending` row differ. Folded by extracting the chain into `calendarDayStatusOf`.
  - Round 4 (v4): NOT converged, 1 P1. Every `weekly_sessions[].exercises[].name` was null on a real plan (the
    reader read `name`, both writers store `exercise_name`; verified at `models.dart:222-224`,
    `lib/core/services/template_service.dart:361`). Folded, plus two test repoints and the registry remap.
  - Round 5 (v5): CONVERGED. 0 P0 / P1 / P2, one P3 (a writer line citation), folded.
  - Amendment after the build (found by Landing 3b's plan review round 1): the strip the user SEES,
    `WeeklyCalendar`, had its own chain (planned checked before missed), so the "one rule for the strip and the
    coach" claim held only for the streak banner. The widget now draws the provider's status (plan section 6).
  - Round 6 (the amendment plus its staged diff, a context-blind Sonnet reviewer with a cell-by-cell brief): no
    P0 / P1; 2 P2, 4 P3. Folded: the old widget drew every past not-done workout as missed whatever its status, as
    Train's week list does, and Landing 1 relied on it, so the shared rule now follows Train (one fewer visible
    change); a swapped past day and a leftover `paused` day are tested; the provider-cache refresh and the
    sign-out window are stated. The fold moves the rule toward the old visible behaviour and adds no writer or
    reader, so no seventh round; the B-pass reviews the code.
- **Commit type:** `fix`, diagnose doc `5b8e3d` (cited by `closes-diagnose:`).

## Ground truth verified (this session, 2026-12-01)

- `morning-alert/index.ts:236-244` reads the snapshot dated yesterday; `message.ts:19,73-74` prints the name as
  today's.
- Both schedule-row writers store `exercise_name` (`PlannedExercise.toMap`, `_normalizeExercises`); no writer of a
  schedule row stores `name`.
- Home's strip chain (`home_provider.dart`) was read line by line before the move; the moved function is the same
  chain, and the strip's output on seven hand-built rows is pinned by a new behavioural test.
- No server code parses `weekly_sessions` or `week_label` (`grep -rn` over `supabase/functions/`); the coach manual
  (`_shared/captain_manual.ts:147,394`) names `current_plan_summary` and its `.week`, both kept.

## Build-time evidence

- `flutter analyze --no-fatal-infos` (whole project): 0 errors, 0 warnings.
- New tests: `test/core/calendar_day_status_test.dart` (31 hand-written rows),
  `test/contracts/coach_snapshot_schedule_as_shown_behavioral_test.dart` (16 tests on real Hive: 10 at the build, 6 added by the B-pass and its delta seat; including a hold
  week through the test clock), `test/contracts/home_strip_day_status_behavioral_test.dart` (the strip itself).
  Repointed, not loosened: `snapshot_keys_test.dart`, `anti_fabrication_regression_test.dart` (the fixture now has
  the generator's real shape), `training_day_predicate_wiring_test.dart` (the moved chain added to its sites).
- **Mutations (rule 21):** 23 mutants (17 + w1-w4, r1, r2 for the amendment), each confirmed applied, every one red (table in diagnose `5b8e3d`). Two
  (the strip passing no row, the strip never "past") first survived; the strip test was written for them and both
  went red.
- **Size:** on a heavy week (6 sessions, 8 exercises each, long names) the never-trimmed keys grow from 3,376 to
  7,308 characters; the trim budget is 8,500 and the server cap 10,000.

## What the founder checks on a device (after the next APK)

Ask the coach "what's my workout today?" and "what's my plan this week?" on a plan with a swapped day: the coach
names the day as Train and Home title it, lists the moved day on its new date only, and names the exercises. In a
hold week, ask "which week am I in?": the coach can say `HOLDING`. On Home's week strip: a past day whose
workout was not done now shows the red missed mark (it showed a grey dumbbell), and a rest-hybrid day shows the rest
dash; the same days in Train's week list read the same.

## B-pass

Accepted: `docs/reviews/coach-parity-l3a-bpass.md`. Three context-blind Sonnet seats on the CI-green head 225199c2
(15 findings, no P0/P1; one real defect: two days with one title but different exercises merged into one coach
session, fixed in 6dad1086 by keying a session on the title and the exercise list), then a delta seat on 6dad1086
(1 P2 test gap, closed by a test with its mutant red). Closure: `docs/audit/coach-parity-l3a-bpass.closure.yaml`.
