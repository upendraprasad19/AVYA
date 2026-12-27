# Unfinished Workout (draft, RESUME, start day) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A workout survives the app being closed, can be resumed, and counts for the day it started, with the streak, the freeze and Monday's credit waiting while it can still be finished.

**Architecture:** The active-workout notifier writes its whole session to one Hive key, the draft, from its `state` setter. A core store reads only the draft's dates and answers one question, `heldDay(now)`; the streak walk, the server settle and the old refill ask it. The notifier rebuilds the session from the draft, so today's RESUME label and discard guard work unchanged.

**Tech Stack:** Flutter, Riverpod 3.2.1, Hive 2.2.3.

**Spec:** `docs/superpowers/specs/2026-12-27-workout-draft-resume-design.md` (founder-approved 2026-12-27)

**Execution mode:** inline, one session, branch `workout-draft-resume`. Tier L, blast radius platform: plan review ×2 before code, B-pass before merge. No migration, no Edge Function.

## Global Constraints

- A workout counts for the IST day it STARTED, never for the plan's day (diagnose a3c8e2 stays fixed: a missed Tuesday trained on Thursday counts for Thursday).
- Same IST day: a draft never runs out. Another IST day: it lives while `now - lastSetAt < 3 hours`. One pure function decides, for an open and a closed app alike.
- A draft that ran out is never saved to history and never offered.
- The draft is never history: no `type`, no `date` field, key outside every existing prefix, not synced.
- Kill switch `configBox['disable_workout_draft'] = true` (default live): no draft is written, read or held, and the session is dated by the finish, as before.
- Every clock read is `nowWall()`; every day key `istDateStr`.
- New words only in `lib/core/copy/wardroom_copy.dart`.
- An unreadable draft is deleted, reported once (`workout_draft_unreadable`), and never throws.

## Decisions the spec leaves to the builder

1. **The draft is written from START**, with `lastSetAt = startedAt`. A workout begun at 23:50 with its first set at 00:10 must hold its day too. RESUME is offered only when at least one set would be saved; a rebuilt app with a zero-set draft deletes it.
2. **When it is written:** in the notifier's `state` setter, when any stored field changed by identity. The 1 s timer changes only `elapsedSeconds` and writes nothing. A change of typed values alone marks it dirty and the next timer tick writes it, so typing does not write per key.
3. **`lastSetAt`** moves when `checkedSets` gains a key (LOG and the old per-set tick), never back on an undo.
4. **RESUME keeps the clock honest:** `_workoutStartTime = now - draft.elapsedSeconds`, so closed hours do not count. A rebuilt session is PAUSED (no timer) until the workout screen opens.
5. **The draft goes** in `cancelWorkout` and right after a successful `markCompleted`, BEFORE the bookkeeping, so its streak reckon is not held. A failed mark keeps the draft.
6. **The hold covers the whole settle.** `StreakSettle.historyReady` is false while a day is held: the server then judges nothing and gives no Monday credit, and still refunds. The old device mode defers `refillIfNewWeek` and the persisting reckon the same way. The read-only walk skips the held day as it skips today.
7. **The phase change is not held:** the new week's workout must show after midnight. Residual: a repeat-or-advance decision on the last Sunday may read that Sunday as not done.
8. **RESUME labels** follow the session's day: a card for another day says START (its guard still asks). The new Home card shows for every unfinished workout with a set.
9. The missed line names the day: "Yesterday's" when it was yesterday, else the weekday. It stays until dismissed.

## Review Focus

1. **App killed between a LOG and the disk write:** the write starts in the LOG's own state change, not on a timer. Task 2.
2. **Running out while the workout screen is open:** the session ends, nothing is saved, the missed line shows; not while a save runs. Task 5.
3. **Another account signs in on the phone:** its Home shows no unfinished workout; the first account's draft is untouched unless sign-out wipes its box. Task 3.
4. **LOG after midnight extends the hold:** the timer re-arms from the new `lastSetAt`. Task 5.
5. **A paused rebuilt session must not block restore retries** (`app.dart` `busy`). Task 3.

---

### Task 1: The draft store and its rule

**Files:**
- Create: `lib/core/services/workout_draft_store.dart`
- Test: `test/contracts/workout_draft_hold_behavioral_test.dart`
- Modify: `lib/core/services/telemetry/telemetry_event_kinds.dart`

**Produces:**
```dart
const Duration kWorkoutDraftWindow = Duration(hours: 3);
bool workoutDraftLives({required DateTime startedAt, required DateTime lastSetAt, required DateTime now});
class WorkoutDraftStore {
  static const key = 'workout_draft', missedKey = 'workout_draft_missed', killSwitch = 'disable_workout_draft';
  static bool get enabled;
  static void write(Map<String, dynamic> draft);   // owner open, else no-op; unawaited put
  static Map<String, dynamic>? read();             // readable AND alive, else null; no writes
  static String? heldDay();                        // draft's start day when it is before today and alive
  static DateTime? heldUntil();                    // lastSetAt + window, when held
  static bool sweep();                             // deletes a dead or unreadable draft; with sets > 0 records missedKey; true when it removed one
  static void remove();
  static String? missedDay(); static void clearMissed();
  static void Function()? onHeldDayReleased;       // set by DayRolloverObserver
}
```
Draft map: `{v: 1, started_at, last_set_at (UTC ISO), saveable_sets: int, session: Map}`.

- [ ] Failing tests: lives at 23:15 → 00:05 last set 23:50; dead at exactly 3 h on another day; alive after 20 h on the same IST day; alive when `now` is before `lastSetAt`; `heldDay` null on the start day; `sweep` records the day only when `saveable_sets > 0`; malformed map, wrong `v`, missing dates → `read` null, `sweep` deletes, one event; kill switch → every read null.
- [ ] Run red, implement, run green, commit.

### Task 2: The session writes itself

**Files:**
- Create: `lib/features/train/services/workout_draft_codec.dart`: `Map<String, dynamic> encodeWorkoutSession(ActiveWorkoutData)`, `ActiveWorkoutData? decodeWorkoutSession(Map)`
- Modify: `train_provider.dart` (`state` setter, timer tick, `cancelWorkout`, `_persistCompletionWrites`)
- Test: `test/contracts/workout_draft_round_trip_behavioral_test.dart`

Stored: `workoutDay` (every field), `exercises` (every field), `elapsedSeconds`, `checkedSets`, `setInputValues`, `warmUpSets`, `sessionDetrainingFactor`, `readinessLevel`, `suggestedInputs`, `reopenedExercises`, `loggedInChat`, `sessionId`, `sessionStartedAt`, `plannedSnapshot`, `readinessDrop`, `everythingLoggedOnce`, `logSeconds`. Not stored: `isComplete`, `isSaved`, `detectedPRs`, the superset picking mode, `lastBeforeSave`.

- [ ] Failing tests: a session with every stored field set to a non-default value survives encode → JSON text → decode with every field equal; a source check that each `final` field of `ActiveWorkoutData`, `WorkoutDayData` and `ExerciseData` is named in the codec or in the not-stored list. Then through the real notifier and a real box: START, LOG, undo, swap, add, remove, move each change the stored draft; a timer tick alone does not; a typed value is stored after the next tick; nothing is written while a save runs, after it, or in review.
- [ ] Run red, implement, run green, commit.

### Task 3: RESUME

**Files:**
- Modify: `train_provider.dart`: `build()` returns the session of a readable draft with sets; `void restoreDraft()` (only when no `workoutDay`); `void ensureRunning()`; `bool get isPaused`
- Modify: `active_workout/screen.dart` `initState` (post-frame `restoreDraft()` then `ensureRunning()`), `app.dart:55` (`busy` false while paused), `day_rollover_service.dart` (`restoreDraft` in `_doRolloverWithRef`), `home_screen.dart` `initState`
- Test: `test/contracts/workout_draft_resume_behavioral_test.dart`

- [ ] Failing tests: LOG 2 exercises, dispose the container, new container: same exercises, sets, values, `everythingLoggedOnce`; `isPaused`; `ensureRunning` after 40 minutes closed continues from the stored seconds; FINISH after RESUME writes the same `exlog_` rows as without the kill; a second account sees nothing; the workout route opened directly shows the session, not "No workout in progress"; `beginWorkoutWithReadiness` asks before replacing a rebuilt session.
- [ ] Run red, implement, run green, commit.

### Task 4: The day it started

**Files:**
- Modify: `train_provider.dart`: the three `resolveSessionDate(... now: ...)` calls pass `state.sessionStartedAt ?? nowWall()` (START passes its own start), behind the switch; delete-draft after the mark
- Modify: `resolveStreakWeekState`: new `bool countStartedWeek = false`; when true and `workoutDate` is in an earlier calendar week than today, count that week's Monday to Sunday by `getScheduleForDate`, `weekIsCurrent: true`, `weekStartDate` that Monday. `workout_completion_bookkeeping.dart` passes true only for `CompletionDoor.activeWorkout`, so a coach log for an old week still earns no credit
- Test: `test/contracts/workout_start_day_behavioral_test.dart`; extend `session_date_and_home_start_behavioral_test.dart`

- [ ] Failing tests, real notifier, test clock: Friday 23:15 → 00:20: `schedule_<Fri>` completed, `schedule_<Sat>` still planned, `wlog_<Fri>`, `exlog_<Fri>`; started 00:10 Saturday → Saturday; missed Tuesday trained Thursday → Thursday; Sunday 23:15 → Monday 00:20 completes the 5th of 5 → `current_streak_weeks` +1 once, streak row for Sunday's week; the same with a new phase starting that Monday; a coach door for last week adds nothing; switch off → finish day.
- [ ] Run red, implement, run green, commit.

### Task 5: Streak, freeze and Monday's credit wait

**Files:**
- Modify: `workout_repository.dart` `_calculateStreak` (skip the held day before the fresh-miss test), `reckonStreakDecayAndPersist` (persist only when nothing is held); `streak_settle.dart` `historyReady`; `streak_progress_service.dart` `refillIfNewWeek` (defer after the server-mode branch)
- Modify: `day_rollover_service.dart`: `sweep()` first in `_doRolloverWithRef`; a timer to `heldUntil()`; on resume the same check; `onHeldDayReleased` = refill, reckon, invalidate streak, freeze, today, calendar, plan
- Modify: `train_provider.dart` `void dropIfOver()` (not while `isCompleting`)
- Test: `workout_draft_hold_behavioral_test.dart`, plus one case in `test/sync/streak_settle_wire_test.dart` (`p_history_ready: false`, no candidates, while held)

- [ ] Failing tests, in server mode and in the old mode, freeze stock 0 and 1: rollover at 00:00 with a Friday draft: no candidate, stock unchanged, streak unchanged; completed 00:20: streak +1, stock unchanged; discarded: Friday judged at once; run out: judged when the timer fires, session gone, missed line set, nothing in history; Sunday → Monday: no credit while held, then old week judged with the old stock BEFORE the credit; LOG at 00:30 moves the end to 03:30; a draft from today holds nothing.
- [ ] Run red, implement, run green, commit.

### Task 6: Home

**Files:**
- Create: `lib/features/home/widgets/unfinished_workout_card.dart`
- Modify: `home_screen.dart` (above the TODAY label), `train_provider.dart` `bool isSessionOf(DateTime? day)`, the three RESUME labels (`home_screen.dart`, `hero_cards.dart`, `planned_expansion.dart`), `wardroom_copy.dart`
- Test: `test/features/home/unfinished_workout_card_test.dart`

Words: `Unfinished workout` / `{workout} · {n} sets logged` (1: `1 set logged`) / `RESUME` / `DISCARD`; dialog `Discard this workout?` / `Your logged sets will be lost.` / `KEEP` / `DISCARD`; missed `{day} workout wasn't completed, so it wasn't saved.`

- [ ] Failing tests: shown with 12 sets, not with 0; RESUME opens the route with the session; DISCARD asks, KEEP leaves it, DISCARD empties session and draft; Friday's draft on Saturday: card for Push, Today card says START; missed line "Yesterday's" and "Friday's", gone after dismiss and not back after a restart; no overflow at 320 px with text ×2.
- [ ] Run red, implement, run green, commit.

### Task 7: Records and checks

- [ ] Diagnose-doc for the finish-day defect (recurrence of a3c8e2's area, its mirror), SoT registry entry `workout_draft` with its behavioral tests, `docs/naming_conventions.md` rows, `active-session.md` and `streak-rank-phase.md` rules, shifted registry line ranges.
- [ ] Break each guard once (rule 21), on GitHub: window `<` → `<=`; hold without the credit; start day → finish day; week count off; draft removed after the bookkeeping; kill switch ignored; `lastSetAt` moved by typing; owner check removed; closed hours counted; label by any session.
- [ ] `flutter analyze --no-fatal-infos`, gate loop, PR, `land_pr.sh --ci-only`, B-pass, plan-review record, then ask the founder to merge.
