# Captain's Log, AS1c pattern (OI-719): the usual training weekdays as one pure rule

Plan v3.1, 2026-12-20, on main `16dc1d03f`. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §3 (row "Training pattern: weekdays, session length") and §5 AS1c (the split in four; this is piece 2). Starting text: the rules written out on OI-719 and the five points that entry says this plan must fold. v1 was read by two context-blind seats and v2 by a third (Review log).

## Scope

One learned fact, **the usual training weekdays**: the weekdays a user usually trains on, from completed-session rows, with a `FactConfidence`. Pure functions in one file, no reader in `lib/` until AS2 (the Captain's Log screen), nothing stored, no flag, nothing a user sees.

**Cut from this landing by evidence: the usual session length.** v1 built it from a workout log's `duration_seconds`. That field has two meanings, stored the same way (F3), so a median over it is not a session length. It is OI-721, with what it needs and who needs it (the design's T2 row, "session length the user completes", AS5b); the design row and OI-719 are amended to say so. Nothing in this landing reads a duration.

Not in scope: the usual training HOUR (`usualTrainingHour`, AS1c1, merged; a separate fact that AS2 shows beside this one); the session-changes store (OI-717) and its sync (OI-718); any change to `getDayOfWeekCompletionStats` or its callers.

## Facts (read 2026-12-20 at `16dc1d03f`; F1, F2, F4 and F5 confirmed by review seat A, F3 found by it and re-read by me)

- **F1 (the rows).** `WorkoutRepository.getWorkoutLogs()` (`lib/features/train/repositories/workout_repository.dart:896`) returns the workout-box rows whose `type == 'workout_log'`, newest first by `completed_at` text. These are the rows every count and history reader calls a workout (the header comment of `markCompleted`, `workout_write_service.dart:727-735`). `WorkoutWriteService.markCompleted` (`:656`) writes one per IST day key (`wlogKey`, `'date': dateStr` at `:740`), replacing the day's row. The restore writes the same shape (`sync_workout.dart:1039-1049`). A `wlog_` row can outlive its schedule row's reset to planned or skipped (`workout_write_service.dart:692-695`): it still counts as a workout for every history reader, and so here.
- **F2 (other rows carry a `date`).** `exlog_` rows in the same box also have `date`; they have no `type: 'workout_log'`. A reader that tests `date` alone would count exercises as sessions.
- **F3 (why no session length).** `markCompleted` stores `duration_seconds` from its caller. The Active Workout passes the session's elapsed seconds (`train_provider.dart:2652`, `state.elapsedSeconds`). The coach's chat card passes the SUM of its timed and cardio exercise durations (`conversational_log_handler.dart:480-487`, `:574`, `:652`), with the same default `completed_via: 'app'`. A tap or the typed backstop passes 0. A restored row has no `completed_via` at all (the cloud table has no such column; `sync_workout.dart:1039-1054`). So one field holds a session's wall time or a sum of plank seconds, and nothing on the row says which.
- **F4 (the other weekday rule).** `getDayOfWeekCompletionStats` (`workout_repository.dart:1161`) counts, per ISO weekday, the eligible and the completed SCHEDULE days among IST days 1 to 56 before today (`_eligibleDaysBack`, `:277`), not before the user's anchor day, through `classifyScheduleDay` (`lib/core/utils/schedule_day_eligibility.dart:41`). It never sees today. It sees a day only through its schedule row: a rest row is excluded even when a session was logged on it; a `logged` row counts when its status is `completed`; a planned day not done is eligible and not completed. It answers "how often is a planned weekday done", for the coach's skip insight (`pattern_detector.dart:390`).
- **F5 (helpers).** `parseDayKey` / `dayKeyOf` (`lib/core/utils/day_key.dart`, imports nothing): a strict `yyyy-MM-dd` key to a UTC calendar date and back. `FactConfidence` (`lib/core/utils/fact_confidence.dart`): `notEnoughData`, `low`, `medium`, `high`; `usable` is medium or high.
- **F6 (tier).** One new file under `lib/features/train/services/`, tests, docs: expected blast radius `feature`, tier M. Measured over the full path list before the commit.
- **F7 (a test that governs the adapter).** `test/contracts/no_top_level_duration_seconds_reads_test.dart` bans a variable named `log` reading the quoted duration field. This landing reads no duration; the adapter's parameter is named `wlogRow`.

## Design

### D1. One pure file

`lib/features/train/services/training_pattern.dart`. Imports `day_key.dart` and `fact_confidence.dart` only. No clock, no Hive, no Flutter: a plain `dart` process can load it (T1z does).

### D2. The types

```dart
typedef TrainingPattern = ({
  String? fromDay,            // the earliest session day counted; null when none
  String? lastDay,            // the latest session day counted; null when none
  String? toDay,              // today; null only when todayKey is not a day key
  int spanDays,               // fromDay to lastDay, both included; 0 when none
  int sessions,               // days with a session in the window
  Map<int, int> byWeekday,    // ISO weekday (1 = Monday) -> session days; only weekdays above 0
  List<int> usualWeekdays,    // ascending ISO weekdays
  FactConfidence confidence,
});

/// The day key of a stored row when it is a workout log, else null.
String? sessionDayOf(Object? wlogRow);

/// The session days of [rows] (rows that are no session left out).
List<String> sessionDaysOf(Iterable<Object?> rows);

TrainingPattern trainingPattern(Iterable<String> sessionDays, String todayKey);

const int kPatternWindowDays = 56;        // today and the 55 days before it
const int kPatternLowSessions = 3;
const int kPatternUsableSessions = 6;     // the design's bar
const int kPatternUsableSpanDays = 21;
const int kPatternHighSessions = 12;
const int kPatternHighSpanDays = 42;
const int kPatternRecentDays = 14;        // a session in today or the 13 days before it
const int kUsualWeekdayMinSessions = 2;
```

### D3. The adapter

**A canonical day key** (used throughout D3 and D4) is a string `k` for which `parseDayKey(k)` is not null AND `dayKeyOf(parseDayKey(k)!) == k`. `parseDayKey` alone is looser: it accepts `'2026-+1-05'`, `'2026-12- 5'` and `'2026-12-+9'` (`int.tryParse` takes a sign and spaces), which no writer produces; those are NOT canonical and are treated as bad keys everywhere here.

`sessionDayOf(wlogRow)` is the row's `date` when ALL hold, else null: the row is a `Map`; its `type` is exactly `'workout_log'` (F2); its `date` is a `String` (tested with `is String`, never cast) that is a canonical day key. It never throws, whatever the row holds. `sessionDaysOf` keeps the order given. AS2's service will be `trainingPattern(sessionDaysOf(WorkoutRepository.instance.getWorkoutLogs()), istTodayStr())`; this landing adds no caller.

### D4. The rule

1. **Today.** If `todayKey` is not a canonical day key: every field empty (`fromDay`, `lastDay`, `toDay` null; `spanDays` 0; `sessions` 0; empty map and list; `notEnoughData`). Otherwise `toDay` is `todayKey`, always.
2. **Window.** The days `today - 55` to `today`, both included (8 weeks: each weekday occurs exactly 8 times). Today is in: a completed session is a finished fact.
3. **A session is a day.** The kept days are the SET of the given keys that are canonical day keys inside the window (canonical keys are unique per day, so a set of strings is a set of days). A key named twice counts once; a key that is not a canonical day key, is after today, or is before `today - 55`, is ignored. Order matters for nothing.
4. **No kept day:** `fromDay` and `lastDay` null, `spanDays` 0, `sessions` 0, empty map and list, `notEnoughData` (and `toDay` today, by step 1).
5. **`sessions`** is the number of kept days; **`fromDay`** the earliest and **`lastDay`** the latest of them; **`spanDays`** the number of days from `fromDay` to `lastDay`, both included (1 when there is one session day): the stretch the sessions cover. It does not grow while the user is idle (v2 measured it to today, so a 12-day burst became `medium` on its 13th idle day). `fromDay` is not a history start: the function is given sessions only.
6. **`byWeekday`** counts kept days by the weekday of the DAY KEY (`parseDayKey(day)!.weekday`: a UTC calendar date, so the weekday of the IST day the session was logged for, in every device zone).
7. **`usualWeekdays`.** Let `lastCounted` be today when today is a kept day, else yesterday (a day that is not over is not a miss). `occurrences(w)` is the number of days `d` with `fromDay <= d <= lastCounted` whose weekday is `w` (`fromDay` is never after `lastCounted`: if the only kept day is today, both are today). A weekday `w` is usual when `byWeekday[w] >= kUsualWeekdayMinSessions` AND `2 * byWeekday[w] >= occurrences(w)`.
   Worked, each a test with literal dates (today is Sunday 2026-12-20 unless said; the window's first day is Monday 2026-10-26): (a) sessions on all 8 Mondays, nothing else: Monday usual. (b) Mondays 10-26, 11-02, 11-09, 11-16 only (4 of 8): usual (8 >= 8). (c) Mondays 10-26, 11-02, 11-09 only (3 of 8): not usual (6 < 8). (d) today Wednesday 2026-12-16 with no session, sessions on Mondays 11-30, 12-07, 12-14: Monday occurred 3 times: usual; with 11-30 alone: not (under 2). (e) today Monday 2026-12-14, sessions today and 12-07 only: occurrences 2, sessions 2: usual. (f) a session on each of the 56 days: all seven usual. (g) sessions on 12-18 and 12-19 only: none usual.
8. **Confidence.** By `sessions` and `spanDays`, then capped by recency:
   - under `kPatternLowSessions` (3) sessions: `notEnoughData`;
   - `high` when `sessions >= 12` AND `spanDays >= 42`;
   - else `medium` when `sessions >= 6` AND `spanDays >= 21`;
   - else `low`;
   - then, if `lastDay` is before `today - 13` (no session today or in the 13 days before it): at most `low` (`notEnoughData` stays).
   The cap is one step: a `high` or a `medium` history becomes `low` on its 14th idle day, with no stop at `medium`.
   A once-a-week user has at most 8 sessions in the window, so is never `high`: `medium` from the 6th week (6 sessions, span 36). Stated, intended: `high` means three or more sessions in most weeks.
   **These bars are proposals (design OQ-AS2: each landing proposes, the founder approves).** The design's cell says "6 sessions"; this plan adds the 21-day and 42-day spans, the 12-session `high` and the 14-day recency cap, and amends the cell. They are put to the founder as one point on the task board; no screen reads them before AS2, so a change of a number then is a one-line change with its tests.
   Why the span: 12 sessions in 12 days describe 12 days, not a weekly habit (v1 called that `high`). Why the recency cap: a user who trained Monday, Wednesday and Friday for 4 weeks and stopped keeps those weekdays "usual" by the share rule for about 5 more weeks; the cap makes the fact not usable from the 14th idle day. The fields are computed whatever the confidence; a reader shows the fact only when `confidence.usable` (AS2's rule, stated here so the two agree).

### D5. Why not `getDayOfWeekCompletionStats`

The design row named it. It answers another question (F4): planned weekdays done, not weekdays trained. It never sees today, does not see a session logged on a rest day, and counts planned days that were skipped. The pattern reads workout-log rows only. `getDayOfWeekCompletionStats` is untouched and no equality between the two is pinned.

### No flag. Rule 25.

No surface reads the fact. No coach tool, prompt or server function states a usual training weekday (review seat B grepped `supabase/functions`; its hits are in its report and none states this); `docs/architecture/coach-one-rule.md` gains no row. When the coach later states it, it reuses this rule through a `_shared/` port.

## Tests (written first)

| | File | What it pins |
|---|---|---|
| T1 | `test/features/train/training_pattern_test.dart` (new; plain `flutter_test`, no Hive) | Every step of D4 as literal cases, fields compared one by one (a record holding a Map is not `==`): the seven worked examples with their dates; the window's edges (`today - 55` kept, `today - 56` ignored, today kept, tomorrow ignored); bad keys (`''`, `'2026-02-30'`, `'2026-12-20T10:00'`, and the three non-canonical spellings of D3, each beside the canonical key of the same day: counted once, through the canonical one only); a bad and a non-canonical `todayKey`; a key given twice and ten times; `fromDay`, `lastDay`, `spanDays` (1 for one session day, wherever it is; 56 for sessions on the first day and today); 12 sessions on 12 consecutive days with 0, 13 and 14 idle days after them (all `low`); 6 sessions in 8 days with 13 idle days (`low`); `byWeekday` has no zero-count key and `usualWeekdays` is ascending; every confidence edge: sessions 2, 3, 5, 6, 11, 12 crossed with spans 20, 21, 41, 42, and `lastDay` at `today - 13` (not capped) and `today - 14` (capped) for a medium and a high history; the idle Monday-Wednesday-Friday user week by week (usual weekdays kept, confidence `low` from day 14); today at a month start, a year start (2027-01-01) and a leap day (2028-02-29); an unmodifiable input list and a one-shot iterable accepted; one stray session on the window's first day plus five in the last week (6 sessions, span 56: `medium`, and `usualWeekdays` EMPTY, the limit below). `sessionDayOf`: a workout log row; an `exlog`-shaped row with a `date` (null); `type` missing, a wrong string, a non-string; `date` an int, a DateTime, a bad key, missing; a non-Map; null; none throws. `sessionDaysOf` keeps order. **Against a reference written another way** (epoch-day integers from a hand-written civil-date formula, a 56-slot boolean array, no `parseDayKey`, no shared helper): 400 histories from fixed seeds, half random (0 to 80 keys over 70 days around the window, 15 % bad keys, duplicates, the list shuffled) and half structured (a weekday set trained with a miss rate, a start day, an idle tail), every field equal, with counters proving the set reaches: a usual weekday; a weekday with 2 or more sessions that is NOT usual; the tie `2 * sessions == occurrences`; each confidence level; a recency-capped medium and high; `lastCounted` as yesterday and as today. |
| T1z | `test/contracts/training_pattern_zone_probe_test.dart` with `test/fixtures/training_pattern_zone_probe.dart` (new; the AS1c1 probe's shape, through the shared spawn helper) | The rule gives the SAME answer in every device zone: the probe prints the pattern of one fixed history whose window crosses a daylight-saving change (today 2026-11-20, so the window holds 2026-11-01, the US change) under `TZ=Asia/Kolkata`, `America/New_York`, `Pacific/Auckland` and `UTC`, each child printing its offset first; the test requires the pattern line (not the offset line) to be the same literal text from all four. The history is fixed in the probe and built to sit on the edges local arithmetic gets wrong: sessions on `today - 56` (out), `today - 55` (in), 2026-11-01 and 2026-11-02 (either side of the US change), 2026-09-26 and 2026-09-27 (the New Zealand change), today, and a weekday whose share is exactly the tie. The probe also holds the same rule written on LOCAL dates behind `--base` (`DateTime(y, m, d)` and `subtract(Duration(days: n))`); the test requires the `--base` line to DIFFER from the rule's under at least one of the two daylight-saving zones, named in the test after it is measured at the build (the confirming seat measured: backward subtraction differs under Auckland only, a forward walk under New York only), which proves the probe can see the defect (the AS1c1 probe's second leg). The spawn is declared as `spawn_sites_guard_test.dart` and `spawn_env_manifest_test.dart` require. This is what catches day arithmetic done on local dates (a 23- or 25-hour day), which no IST or UTC process can show. Skipped on Windows only. |
| T2 | `test/features/train/training_pattern_rows_test.dart` (new; a real workout box, `wwsTestSetup`; as built no clock is pinned, because no assertion reads one: every case passes its own date or a literal row, and the file is green under UTC and New York, code review CR-4) | A row written by the real `markCompleted` comes back through `getWorkoutLogs()` and `sessionDaysOf` as the pinned IST day. A literal row whose `date` is `2026-12-20` and whose `completed_at` is `2026-12-19T20:00:00.000Z` gives `2026-12-20` (the day key, not the stamp's date). An `exlog_` row and a completed `schedule_` row put beside them are not sessions. A fourth case runs the whole chain: six real completions over three weeks give the expected pattern (6 sessions, span 18, Mondays and Thursdays usual, `low`). |
| T3 | `test/contracts/athlete_state_registry_test.dart` (extended; its `codeOnly` helper) | The registry rows name the functions, the file and the tests. `training_pattern.dart` imports exactly the two files of D1 and (comments and strings removed) contains none of `DateTime(`, `DateTime.now(`, `DateTime.parse(`, `tryParse(`, `fromMillisecondsSinceEpoch(`, `.toLocal(`, `Hive`, `duration` (case-sensitive: `Duration(` and `DateTime.utc(` are allowed and needed). Since the code review (CR-3) the file's whole text, strings and comments included, also may not name the stored key `duration_seconds`. **No reader until AS2:** no file under `lib/` imports `training_pattern.dart` (an import scan in the form of the existing `_ruleFileImporters`, which also finds an export, an alias and a part), and no other file under `lib/` contains the names `trainingPattern`, `sessionDayOf`, `sessionDaysOf` or `TrainingPattern` as a whole word (so a tear-off is found too). Each scan with liveness cases. |

Mutation proof (rule 21), one mutant at a time in a scratch worktree, the four files in each run: the window 56 as 55 and 57; today left out; a day after today kept; a day before the window kept; duplicates counted twice; `fromDay` as the window's first day; `lastDay` as today; `spanDays` without its + 1, and measured to today; `lastCounted` always today, always yesterday; `occurrences` without its last day, without its first day, over the whole window; each clause of the usual test dropped, `>` for `>=` on each, the factor 2 as 1 and 3; `kUsualWeekdayMinSessions` 1 and 3; the weekday as `weekday % 7`, as the index in the window; the day arithmetic on a local `DateTime` (red only in T1z, as designed); each confidence number by one in each direction; the span clause dropped from `medium`, from `high`; `high` tested after `medium`; the recency cap dropped, off by one each way, applied to `notEnoughData` (making it `low`); the adapter without the `type` test, with a cast in place of `is String`, keeping a bad date, keeping a non-canonical date, reading the day from `completed_at`; the set taken over raw strings accepted by `parseDayKey` alone; `sessions` counted before the window filter; `fromDay` as the first key given; `usualWeekdays` unsorted (in map order); a zero-count key left in `byWeekday`; `toDay` null on the no-session answer; `usualWeekdays` emptied when the confidence is not usable; the input list sorted or cleared in place (the test passes an unmodifiable list). Every survivor is a missing test.

Before the push: the whole of `test/contracts`, `test/core` and `test/features/train` locally (the lesson of AS1c1: a selection keyed on file names misses a test that walks `lib/`), and a grep of `test/` for every helper the new file calls.

A stated limit of T1: the reference is a second implementation by the same author from the same text, so it catches slips, not a misreading of the rule; the seven worked examples and the review of this plan are what hold the rule's meaning.

## Registry, docs

- `docs/architecture/athlete-state.md`: a Rules row "Usual training weekdays" (`trainingPattern` over `sessionDaysOf`; readers "none until AS2"); a Learned-facts row with the bars; the Learned-facts row "Usual training hour" loses its sentence that the training pattern will give the hour a confidence (it will not: the hour stays its own fact with no level, and AS2 shows it only beside a usable pattern); a short section with the limits: the window; `fromDay` is the first session in the window; the share rule keeps an idle user's weekdays and the recency cap is what hides them; a stray early session lengthens `spanDays`, so a usable fact can have NO usual weekday (a reader shows the fact only when it is usable AND the list is not empty); a workout log that outlived its schedule reset counts; why this is not the skip-rate rule; why there is no session length (OI-721).
- `docs/sot_registry.yaml`: concept `hive_field_name_wlog` gains a reader entry for `sessionDayOf` (`fields_read: [type, date]`, the test paths).
- The design doc: the §3 row split again (weekdays: this landing, with the bar cell amended to the D4 step 8 numbers marked as proposals; session length: OI-721, needs the door on the row); the T2 row of the §4 table names OI-721 as what it waits on.
- The task board's "points to confirm" gains one: the weekday fact's bars (6 sessions over 3 weeks to be shown; 12 over 6 weeks for high; hidden after 14 idle days).
- `docs/naming_conventions.md` §9: usual training weekdays, session day; "usual training hour" is a separate fact.
- `lib/features/train/CLAUDE.md`: one sentence beside the training-hour paragraph.
- Board: OI-719 closed and archived by the landing (`closes-oi: OI-719`), its text first corrected for the cut; OI-721 filled in, as an open defect with an owner and not an intention: F3 with its lines, plus the two things F3 leaves out (the FINISH dialog lets the user type the duration, so the Active Workout's value is the user's own figure for the session; an `exlog_` row's `coach_logged` flag is device-local and never pushed, so it cannot mark the day after a restore); who needs it (the design's T2 row, AS5b); the smallest fix (the chat card passes its own `completed_via`, and only a row stamped by the Active Workout gives a length: a restored row then has none, "not recorded"); the fuller fix (the stamp in the cloud, with OI-718's schema work, so a length survives a reinstall); `Blocked on`: its own plan before AS5b, `account` tier (it changes `markCompleted`'s callers); the design's T2 row and OI-717 / OI-718 point at it; OI-717's "Blocked on" loses "OI-719 lands first" and keeps its OQ-AS1 sentence.
- The task board and memory after each step.

## Tier, reviews, landing

Tier M, blast radius `feature` (F6), inline execution. Review 2 ran on v2 and asked for changes; a confirming pass by a fresh seat on this v3, then tests first, the build, the mutants, the local gate loop and whole-project analyze, CI through `land_pr.sh <pr> --ci-only`, an independent code review on `ci-green`, findings folded, `land_pr.sh <pr>`.

## Rollback

`git revert` of the merge. Nothing is stored, read or shown.

## Review log

**Round 1 (2026-12-20, two context-blind seats on v1, both `needs-changes`, no P0).** Reports: the session scratch files `as1cp/review_r1_A.md` and `as1cp/review_r1_B.md`. Folded into v2:

- R1A-4, with what I found on re-reading it: the chat card stores a SUM of timed-exercise durations in the same field and with the same door stamp as the Active Workout's elapsed time (F3). **The usual session length is cut from this landing** (OI-721). This also retires R1A-1 / R1B-1 (the adapter and a double or string duration: nothing reads a duration now), R1A-3 (the duplicate rule's order: days are a set), the P3 on a tiny length, and R1B-6's median mutant.
- R1A-2 / R1B-5 (one empty shape; `toDay`): D4 steps 1 and 4.
- R1A-5, R1A-6 (the adapter must test `type` and must not cast `date`): D3, F2.
- R1A-7 (no recency) and R1A-8 (confidence counted sessions, not weeks): D4 step 8, `lastDay` and `spanDays` in the record, with the two users the seat computed as tests.
- R1A-9 / R1B-2 (the registry sentence promising the hour a confidence): the Registry list.
- R1B-3 (the ban list missed local `DateTime` construction; no test could see a daylight-saving slip): the T3 list, and T1z.
- R1B-4 (the no-reader pin): an import scan plus whole-word names, types included.
- R1B-7 (seeds, structured users, boundary counters, an independent reference): T1.
- R1B-8 (clock-dependent real-box case; `date` against `completed_at`): T2 (as built no case reads the clock: see the T2 row).
- R1B-9 (no SoT reader entry): the Registry list.
- R1B-10 (a wlog row can outlive a schedule reset): F1 and the limits section.
- P3s: literal dates in the worked examples; the cross-references to OI-719's points removed; the stray-early-session limit; OI-717's blocker keeps its OQ-AS1 sentence; the second-implementation limit stated; F4 names the anchor.

**Round 2 (2026-12-20, one fresh context-blind seat on v2, `needs-changes`, no P0; report `as1cp/review_r2.md`).** It implemented D4 from the text and all seven worked examples matched; it confirmed the cut and that T3's pins can be written. Folded into v3:

- R2-1 (P1): confidence used the span to TODAY, so a 12-day burst was `low`, then `medium` after 13 idle days, then `low`. `spanDays` is now `fromDay` to `lastDay`; the burst cases are tests.
- R2-2 (P1): `parseDayKey` accepts three non-canonical spellings; "a set of keys" and the returned keys were undefined for them. D3 defines a canonical day key and uses it everywhere; tests and a mutant added.
- R2-3: OI-721's text (the typed FINISH duration, the device-local `coach_logged` flag, the smaller fix without a cloud column, its owner AS5b, a blocker): the Registry list.
- R2-4: T1z's history is specified on the edges, and gains the `--base` leg.
- R2-5: the bars are OQ-AS2 proposals for the founder; the design cell is amended; one board point.
- R2-6: a once-a-week user is never `high`; the cap is one step: stated in step 8.
- R2-7: the missing mutants added, with the input-mutation one of round 1 (R1B-6) that v2's log had not named.

**Confirming pass (2026-12-20, one fresh context-blind seat on v3: `converged`, no P0 or P1; report `as1cp/review_r3.md`).** It implemented D3 and D4 from the text: the worked examples, the burst, the idle Monday-Wednesday-Friday user and the once-a-week user all match; the canonical-key rule rejects exactly the three odd spellings; the T1z window edges are right. Its notes are folded as v3.1: a usable fact with an empty weekday list (a limit and a test); T1z's `--base` leg differs under one zone per form, so the test names the zone it measures; a stale mutant reworded; T1z compares the pattern line only; a line cite; the ban list's case; shuffled generator lists; the spawn declarations.


**Build (2026-12-20).** Tests first, then the rule file. Mutation proof: 75 mutants (the list above, plus `||` for `&&` on each compound test, `>` for `>=` on each confidence bar, a throwing adapter, a modifiable returned map and list, unsorted days, and the source ban's own `DateTime(` case), one at a time in a scratch worktree, the four test files in each run: 75 red, none survived, none failed to compile. The rule on a local `DateTime` (written with `copyWith(isUtc: false)`, which no text ban sees) is red in the zone probe only (New York and Auckland), as designed. Whole-project analyze: no warning. The pre-commit gates run by hand over the staged change: all pass.

**Code review (2026-12-20, one fresh context-blind seat on `a3693ed04` after `ci-green`: `needs-changes`, no P0; report `as1cp/review_cr.md`).** Its own implementation from D3 and D4 agreed with the rule file on 6,000 histories; no confidence rose over 640,000 idle days; 13 mutants of its own, 2 real survivors. Folded:

- CR-1 (P1, a false doc sentence): the design doc's "Split in four" item 2 still named session-length functions and rules "written out in the board entry". Reworded.
- CR-2 (P2, its mutant CR-M12 survived): two sessions far apart. T1 now holds two sessions at spans 42, 55 and 56, idle 14, and the pair today and 55 days back: all `notEnoughData`.
- CR-3 (P2, its mutant CR-M9 survived): the `duration` ban blanked strings, so a read of the row's duration by its key passed. T3 now bans the key in the file's whole text.
- CR-4 (P2): the T2 row above said the clock was pinned; it is not and need not be. Corrected, with the comment of T2's first case.
- CR-5, CR-6, CR-7 (P3): three limits added to the registry section (a year under 1000 is no canonical key; a restored row with no cloud `date` takes the UTC date of its stamp; a reader that re-implements the count under other names is caught by review only).
- Its note on OI-721: the coach's auto-completion stamps `'auto'` and a tap its own value; the entry now says so, and that the one-minute example was read from code, not seen on a device.

Both survivors re-run against the fold in the scratch worktree, with a third of the same kind (two sessions `low` only at a span of exactly 56): 3 red, the first two by the new T1 lines and the new T3 line and by nothing else. 78 mutants in all, 78 red.

**Delta review (2026-12-20, one fresh context-blind seat on the fold `f835e190f` after `ci-green`: `accepted`, no P1 or P2; report `as1cp/review_delta.md`).** It confirmed CR-1 to CR-4 closed (both survivors red, five variants of its own red), the three limits and the OI-721 edits true, and this section honest except that it left out the first review's one EQUIVALENT survivor (CR-M14: skipping one day of the occurrence count when the first session is the last counted day changes nothing, because one session never reaches the minimum of 2). 16 mutants of its own; 3 survivors that matter, 3 contrived (a key split in two literals, interpolation, another field name). Its five notes, all folded:

- D-1: the comment giving a reason for writing the banned key in two halves was false. The key is one literal now, behind a named check.
- D-2: that check has liveness cases (a read by key is found, and the token bans do not find it).
- D-3 (its three survivors): one session was pinned as `notEnoughData` only when it was today. T1 now holds one session 1, 13, 14, 20, 41 and 55 days back.
- D-4: the T2 and T3 rows above name the fourth T2 case and the key ban.
- D-5: the design doc's AS1c scope paragraph says the session length was cut.

The three survivors re-run against this fold: red.
