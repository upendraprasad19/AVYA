---
reviewed_at: 2026-12-03T17:45:00+05:30
staged_against: e40cf1505 (diff ea0e20431..e40cf1505) plus the fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats, context-blind: seat A the code and reader lenses, seat B mutation in its own detached worktree of e40cf1505, seat C the records)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 16
verdict: accepted
verdict_note: one P1 (seat A1, confirmed by running the existing test) and the P2s folded and re-proven; every P3 folded or answered (diagnose docs/diagnoses/2026-12-03-finish-banner-badge-one-rule-b3e1a7.md, section "B-pass (PR 414) and its fold"); founder standing authorisation for the coach-parity board (pushes, merges, deploys)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-b3-i, PR #414

The seats ran on `e40cf1505`. Seat A found one P1 by tracing; the coordinator confirmed it by running the existing
test (`log_exercise_flip_behavioral_test.dart` "completeWorkout throws (no Hive)" went red), so CI on PR #414 would
have failed on it. Seat B ran 16 mutants of its own: 5 red, 4 green and real (each now has a test), the rest
equivalent or near-equivalent with reasons. Seat C re-opened every structured registry cite of the three changed files
and found only pre-existing drift plus a wrong test count.

## Seat A (code and readers)

### Finding A1 - P1 - function_exception_swallow
- **file:line:** `lib/features/train/providers/train_provider.dart` (the before-snapshot read inside the banner's try)
- **claim:** a box that cannot be read was swallowed by the banner's catch; `logExercise` and `markCompleted` return failures, so the session ended "complete" with nothing saved, where main threw before any write.
- **status:** accepted, folded: the snapshot read is outside any try again (a closed box fails the completion before any write); new test "a box that cannot be read fails the completion before any write"; mutant F5 (read inside a swallowing try) reddens it and the flip test.

### Finding A2 - P2 - writer_reader_drift (an await before the save loop)
- **file:line:** `train_provider.dart` (the before-walk awaited before the first `logExercise`)
- **claim:** the loop reads the live session (`exercises`, `checkedSets`, `setInputValues`) "before any await"; the yielding before-walk broke that, and `cancelWorkout` during it would save nothing yet still mark the day.
- **status:** accepted, folded: both walks run after the saves (the snapshot holds copies, same answer); nothing awaits before the loop again, so its comment is true.

### Finding A3 - P3 - writer_reader_drift (a write between snapshot and save)
- **claim:** a coach row written for the same name and day after the snapshot and before the save is announced as the session's.
- **status:** stated (diagnose "Stated"): the window is the old scan's own (snapshot at FINISH start, before the first save); pinned by B-pass test F3, which also proves the snapshot is read synchronously.

### Finding A4 - P3 - guard_without_its_mirror (owner during the after-walk)
- **claim:** the owner was checked once, before a walk that yields.
- **status:** accepted, folded: the owner is checked again after both walks; new test switches the account inside the after-walk (mutant F6 red).

### Finding A5 - P3 - test reach
- **claim:** two badge cases pass for a weaker reason than their names; the cost test never timed the yielding walk.
- **status:** accepted, folded: the names say what they pin (the companion case pins that a lower undated row is read); the cost test times both walks against a 2,000 ms order-of-magnitude ceiling (500 ms flaked at 471-568 ms under load, seen by seat B too).

## Seat B (mutation, 16 mutants, none repeating the author's)
Red: `beaten` `>` to `>=`; the name not trimmed; `!a.beaten` removed; each scan failure's telemetry removed (two).
Equivalent: `earlierText.isNotEmpty` (a beaten row's earlier value is finite and positive); `result.success &&`
(`WriteResult.fail` never carries a `logKey`).

### Finding B1 - P2 - guard_without_its_mirror
- **claim:** the dated best key moved on a non-improving day survived (100, 80, 120 would print "was 80").
- **status:** folded: test "a middle day below the running best" (mutant F1 red).

### Finding B2 - P2 - guard_without_its_mirror
- **claim:** dropping the day from the (name, day) key survived.
- **status:** folded: test "one name flagged on two days; the saved row is on the earlier day" (mutant F2 red).

### Finding B3 - P2 - guard_without_its_mirror
- **claim:** an await inserted before either snapshot read survived.
- **status:** folded: test F3 (a write queued as a microtask is not in the before-snapshot; mutant F3 red); the after-snapshot half is covered by the second owner check (A4), so an await there can no longer show another account's lines.

### Finding B4 - P3 - guard_without_its_mirror (yield cadence)
- **status:** folded: a counting `yieldNow` test (750 rows of one name plus a second group: 3 pauses; mutant F4 red).

### Finding B5 - P3 - near-equivalent survivors
- **claim:** `_detailsOf` without `|| values.containsKey`, `flaggedByNameDay` without `isPr`, the floor tie `>=`.
- **status:** answered: each needs two rows of one name and day, which `exlogKey` prevents for device rows; the floor tie changes no value. Recorded, not tested.

## Seat C (records)

### Finding C1 - P3 - doc count
- **status:** folded: 63 targeted tests (12, 13, 8, 30) plus the flip test, after the fold.

### Finding C2 - P3 - pre-existing cite
- **status:** folded: `resolveStreakWeekState` 592-707 (was 554-659, already wrong on main).

### Finding C3 - P3 - pre-existing cite
- **status:** folded: `weeklyStreakAfterCompletion` 728-756, `calendarWeekKey (722)`.

### Finding C4 - P3 - pre-existing prose cites
- **status:** folded: `workoutDayForDate` 769-799; the `current_week` fallbacks 958 / 1206.

### Finding C5 - P3 - stale cite in an edited row
- **status:** folded: `loadAllExercisePRs` at `workout_repository.dart:954`.

### Finding C6 - P3 - reader list read as exhaustive
- **status:** folded: `exlogRows` users listed with "among others" (the PR list and PR series too).

## Founder triage notes
Standing authorisation (coach-parity board): the coordinator triages and folds; nothing here needs a founder call.

## Tuning entry
- **2026-12-03** - blast-radius platform - 16 findings; 0 false_alarm; tuning: none to the lens set. Instance for function_exception_swallow: a new best-effort try that wraps a READ the old code did unguarded changes the method's failure contract (a closed box went from "throws before any write" to "completes with nothing saved"); keep the read outside the try and catch only the new work, and run the tests that assert the old throw (`throwsA`). Instance for guard_without_its_mirror: a yielding walk added before a loop that reads live state "before any await" re-opens a cancel race; defer the walk to after the loop when its input is already a snapshot.
