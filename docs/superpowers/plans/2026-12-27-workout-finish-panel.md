# Finish Panel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When every exercise is logged, a non-blocking panel opens under the exercise list with COMPLETE WORKOUT, + ADD EXERCISE and Not yet; after that FINISH stays fixed at the bottom.

**Architecture:** The session state gets two facts: everything was logged once, and when each exercise was last LOGged. The screen opens and closes the panel on the change of one pure predicate, `finishReady`, and hosts it in a dock under the list. The panel and today's dialog share the duration boxes and one submit function.

**Tech Stack:** Flutter, Riverpod 3.2.1, the existing `active_workout/screen.dart` part library.

**Spec:** `docs/superpowers/specs/2026-12-27-workout-finish-panel-design.md`

**Execution mode:** inline, one session, worktree `finish-panel`. Tier M, blast radius account: plan review ×2 before code, B-pass before merge.

## Global Constraints

- `enable_log_exercise_button` OFF: the screen looks and acts exactly as today (no dock, FINISH at the end of the list, the dialog unchanged).
- The panel never completes by itself, never dims or blocks the list.
- One save path: duration check `finishDurationSeconds`, re-check of `isSaved || hasSaveableSet`, then `setElapsedSeconds` → `ActiveWorkoutPersistence.clearState()` → `onComplete` → close → `completeWorkout()`.
- Everything logged = `allExercisesLogged`; the set count = `workingSetCounts(...).saved`; kg = `liveVolumeKg` (the header's numbers).
- New words only in `lib/core/copy/wardroom_copy.dart`; Wardroom colours, `AppTypography`.
- Nothing new is stored in Hive or the cloud.

## Decisions the spec leaves to the builder

1. **Opening rule:** the panel is scheduled when `finishReady` goes false → true, whatever caused it (a LOG, a removed exercise, a removed extra set, KEEP AS LOGGED), and closes when it goes true → false. `finishReady(data) = allExercisesLogged(data) && data.hasSaveableSet`.
2. **The latch** `everythingLoggedOnce` is set in one place: an override of the notifier's `state` setter, on the same false → true change. A session that STARTS with everything done in chat never makes that change, so it keeps today's FINISH.
3. During the one second before the panel opens, the fixed FINISH already shows; a tap opens the panel at once.
4. In move mode and superset pairing the dock is hidden (both panel and button); their own bars have the way out.
5. "The time at the last logged set" is the latest LOG among exercises that are in the list and still logged, so a LOG that was undone or whose exercise was removed never counts. It applies while everything is logged. The dialog, which opens only when something is not logged, starts from the timer as today: the user may have trained on without logging.
6. When everything becomes logged, a focused set box loses focus, so the keyboard of "type the weight, tap LOG" closes and the panel can show.
7. Each opening starts from the last-LOG time again: a typed time is not kept after Not yet (as CONTINUE today).
8. The list's own + ADD EXERCISE and CANCEL buttons stay where they are.
9. After an exercise is added from the panel, the list scrolls to its card.

## Review Focus

1. **A second tap on COMPLETE while the save runs** (it is not awaited today): one save only, and the dock is hidden until it ends. Task 3.
2. **The save fails:** the FINISH button comes back. Task 3.
3. **Keyboard under the tab shell:** the shell's Scaffold removes `viewInsets` from the inner `MediaQuery`, so the keyboard must be read from the `View`. Task 4.
4. **An exercise un-logged between opening and COMPLETE:** the panel's COMPLETE also requires `finishReady` of the live state; otherwise it saves nothing and closes. The dialog keeps its own check. Task 3.
5. **320 dp phone, text at 2.0:** no overflow, COMPLETE reachable by scrolling the panel. Task 4.

---

### Task 1: Session facts

**Files:**
- Modify: `lib/features/train/services/log_exercise_logic.dart` (after `allExercisesLogged`)
- Modify: `lib/features/train/providers/train_provider.dart` (`ActiveWorkoutData`, `ActiveWorkoutNotifier`)
- Test: `test/contracts/active_workout_finish_panel_behavioral_test.dart`

**Interfaces — Produces:**
- `bool finishReady(ActiveWorkoutData data)`
- `ActiveWorkoutData.everythingLoggedOnce` (`bool`, default false), `.logSeconds` (`Map<String, int>`, exercise NAME → `elapsedSeconds` at its last LOG, default empty), both optional in `copyWith` and carried by it. Keyed by name, so a move needs no remap
- `int finishSeconds(ActiveWorkoutData data)` in `log_exercise_logic.dart`: while `finishReady`, the largest `logSeconds` of the exercises present that have a checked set (`hasCheckedRow`). Not ready, or no such time recorded (flag OFF, a seeded state) → `elapsedSeconds`

- [ ] **Step 1: Failing tests** on the real notifier in a `ProviderContainer` seeded with two 3-set exercises (values recorded for every set):

| Test | Assertion |
|---|---|
| log 1 of 2 | `everythingLoggedOnce` false, `finishSeconds` = the timer |
| log both, the second at 3120 s, then `setElapsedSeconds(4000)` | `everythingLoggedOnce` true, `finishSeconds == 3120` |
| any order (index 1, then 0) | true |
| then `addExercise` | `finishReady` false, `everythingLoggedOnce` true, `finishSeconds == 4000` |
| then `removeExercise` of the added one | `finishReady` true, `finishSeconds == 3120` |
| the added one logged at 4100, undone with `unlogSets`, then removed | `finishSeconds == 3120` |
| `unlogSets` of a logged one | `finishReady` false, the latch stays true |
| skip one, `removeExercise` it | the latch is set by the removal |
| `addSet` then `removeLastSet` after all logged | ready false, then true |
| every logged set marked warm-up | `finishReady` false, latch false |
| a seed where every exercise is chat-done, then a tick | latch false |
| `logSets` that adds nothing | `logSeconds` unchanged |
| everything checked with `toggleSet`, or seeded checked (no `logSeconds`) | `finishSeconds` = the timer, never 0 |
| a move (`applyExerciseMove`) and a tick | both fields kept |
| `startWorkout` again | both reset |

- [ ] **Step 2:** `flutter test test/contracts/active_workout_finish_panel_behavioral_test.dart` → compile failure (undefined names).
- [ ] **Step 3:** Implement. `logSets` writes `logSeconds: {...state.logSeconds, name: state.elapsedSeconds}` in its one state change. The setter:

```dart
@override
set state(ActiveWorkoutData next) {
  super.state = !next.everythingLoggedOnce && finishReady(next) && !finishReady(state)
      ? next.copyWith(everythingLoggedOnce: true)
      : next;
}
```

- [ ] **Step 4:** Same command → PASS. Commit.

### Task 2: One submit and one set of duration boxes

**Files:**
- Modify: `lib/features/train/screens/active_workout/finish_dialog.dart`
- Test: `test/features/train/log_exercise/log_exercise_finish_dialog_test.dart` (must stay green unchanged); `test/contracts/active_workout_set_logging_behavioral_test.dart` (its source pin of the order `onComplete` → pop → `completeWorkout`, lines 505-519, is repointed to `_submitFinish` with `close();`)

**Interfaces — Produces** (library-private):
- `class _FinishDurationBoxes extends StatelessWidget` with `minCtrl`, `secCtrl`, `VoidCallback onChanged`: the DURATION label, the two boxes, `MIN : SEC`, the error line, keys unchanged
- `bool _submitFinish(WidgetRef ref, {required int duration, required VoidCallback close, VoidCallback? onComplete, void Function(Future<void> save)? onSaving})`: false (after `close`) when there is nothing to save or a save already runs (`!live.isSaved && notifier.isCompleting`)
- `_showFinishDialog(..., void Function(Future<void>)? onSaving)`; the boxes start from `logMode ? finishSeconds(data) : data.elapsedSeconds`

- [ ] **Step 1:** Move the code; the dialog calls both. `_submitFinish` passes the `completeWorkout()` future to `onSaving`; an error of the save still reaches the zone as today.
- [ ] **Step 2:** `flutter test` on both files → all PASS, no edit to the dialog test. Commit.

### Task 3: The dock and the panel

**Files:**
- Create: `lib/features/train/screens/active_workout/finish_dock.dart` (`part of 'screen.dart'`)
- Modify: `lib/features/train/screens/active_workout/screen.dart`, `lib/features/train/screens/active_workout/swap_sheets.dart` (`_showExercisePickerSheet` returns `Future<void>`), `lib/core/copy/wardroom_copy.dart`
- Test: `test/features/train/log_exercise/finish_panel_screen_test.dart`

**Interfaces — Consumes:** Tasks 1 and 2. **Produces:** `const Duration kFinishPanelDelay = Duration(seconds: 1)`; keys `finish_panel`, `finish_fixed_button`; copy `activeFinishPanelTitle = 'All sets logged.'`, `activeFinishPanelComplete = 'COMPLETE WORKOUT'`, `activeFinishPanelNotYet = 'NOT YET'`, `activeAddExercise = '+ ADD EXERCISE'`, `activeFinishButton = '✓ FINISH WORKOUT'` (the last two replace the literals in `screen.dart`).

Structure: in LOG mode the `Expanded` list area becomes `LayoutBuilder` → `Column[Expanded(list with the UNDO toast), dock]`, the SAME shape whether or not the dock shows, so the list keeps its State. OFF: the list as today. The panel holds, in one scroll view: title (live region), `countLabel(n, 'set')` + ` · {kg} KG` (`formatKg`; left out at 0), the duration boxes, COMPLETE WORKOUT (primary), then + ADD EXERCISE (outline, small) beside NOT YET (ghost, small). Height cap: `min(0.5 × screen height, 0.7 × list area)`.

Screen State: `_finishPanelOpen`, `_finishPanelTimer`, `_finishSaving`. The existing `ref.listen` compares `finishReady(previous)` with `finishReady(next)`: up → start the timer; down → cancel it and close. Only in LOG mode (OFF: no timer, no unfocus). A tap on the fixed FINISH and NOT YET also cancel the timer. This sits in a method `_onFinishReadyChanged` called as the LAST line of the listener, because the same contract test slices the listener at its first `});`. Completion and `dispose` cancel the timer. Dock shows when: LOG mode, not saved, `everythingLoggedOnce`, no move or superset mode, not `_finishSaving`. The end-of-list FINISH (with its line) shows when the session is saved, the flag is off, or `everythingLoggedOnce` is false.

- [ ] **Step 1: Failing screen tests** (harness `pumpScreen`; LOG by tapping `LOG 3 SETS ✓`). `tapWithRealIo` taps in the real zone, so the delay `Timer` is a real one: one helper waits longer than `kFinishPanelDelay` in `runAsync` and pumps, and both the "opens" and the "does not open" rows use it:

| Test | Assertion |
|---|---|
| last LOG | no panel at once; after `kFinishPanelDelay` `finish_panel` is there, with `6 sets · 2880 KG`; the list is still scrollable and a logged card can be re-opened with the panel up |
| logged in the order 2, 1 | the panel opens |
| one exercise of one set | `1 set · 480 KG` |
| one skipped | no panel, no fixed button, FINISH at the end of the list opens the dialog |
| COMPLETE | `isComplete`, saved `elapsedSeconds` = the last-LOG time although the timer moved on; no `Complete Workout?` dialog; `SHARE YOUR SESSION` shows; `active_session` cleared |
| typed 40:30 | saved 2430; seconds 90 disables COMPLETE and shows `kFinishDurationInvalidMessage` |
| NOT YET | panel gone, `finish_fixed_button` there, exactly ONE `✓ FINISH WORKOUT` in the tree also after a scroll to the end; no re-open after 5 s; a tap opens the panel |
| add: list closed without a pick | the panel is there |
| add: exercise added | fixed button; a tap opens the dialog, which names it; the new card is on screen |
| then logged / then removed | the panel opens again (two tests) |
| fixed FINISH tapped, then NOT YET, both within the first second | no panel later |
| UNDO within the first second | no panel later; fixed button stays |
| tap on LOGGED with the panel open | the panel closes; fixed button stays |
| un-log through the notifier in the same frame as COMPLETE | not complete, panel closed |
| two taps on COMPLETE in one frame | one `completeWorkout` (counting notifier) |
| `completeWorkout` throws | the fixed button is back |
| all chat-logged | no panel; FINISH at the end; the dialog's chat line |
| leave the screen and come back | fixed button, no panel, the last-LOG time in the boxes |
| move mode / superset pairing on at the end of the delay | no dock; it shows when the mode ends (two tests) |
| review of a saved workout | `✓ ALREADY SAVED` only |
| flag OFF, everything checked | no dock, FINISH at the end |

- [ ] **Step 2:** `flutter test test/features/train/log_exercise/finish_panel_screen_test.dart` → FAIL.
- [ ] **Step 3:** Implement. Adding from the panel: await the picker's future; when the list grew, clear `_focusedExerciseIndex`, animate to the end of the list, then `_scrollToExercise(last)`.
- [ ] **Step 4:** Same command → PASS; then the files under `test/features/train` and the three `active_workout_*` contract tests that open the screen. Commit.

### Task 4: Keyboard, viewer, small phones

**Files:** Modify `screen.dart`, `finish_dock.dart`; Test: same file as Task 3.

- [ ] **Step 1: Failing tests**

| Test | Assertion |
|---|---|
| a set's box focused, `tester.view.viewInsets` bottom 300 | panel not visible, its State kept; keyboard gone → visible with a typed duration intact |
| the same with the fixed button | hidden, then back |
| type in a set's box, keyboard up, tap the last LOG | the box loses focus; keyboard gone → the panel shows |
| the panel's MIN box focused, keyboard 300 | the panel stays |
| both under an outer `Scaffold` with a bottom bar (the shell's shape) | same results |
| last LOG from the full-screen viewer | the panel is there after the viewer closes |
| 320 × 640 at text 1.0 | COMPLETE fully on screen |
| 320 × 640 at text 2.0, and with the keyboard up | no overflow; COMPLETE reachable with `ensureVisible`; panel height ≤ half of the screen |

- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement: the State mixes in `WidgetsBindingObserver`; `didChangeMetrics` and a `FocusManager` listener call one method that sets `_keyboardForSetBox`: inset (`View.of(context).viewInsets.bottom`) 0 → false; focus inside the dock → false; focus in another text field → true; otherwise unchanged (the keyboard is closing). Hidden = `Offstage` + `ExcludeFocus`, so the panel keeps its State.
- [ ] **Step 4:** Run → PASS. Commit.

### Task 5: Proof and documents

- [ ] **Step 1:** Break each once and see its test go red, restoring from a copy: the latch in the setter; `logSeconds` in `logSets`; the unfocus; the close on ready → not ready; the `isCompleting` guard; the dock condition for move mode; the View-based inset (replace by `MediaQuery`). Record break → number of red tests in the plan-review record.
- [ ] **Step 2:** `docs/sot_registry.yaml`: new concept `active_workout_finish_panel` (writers: the setter and `logSets`; readers: the dock, the dialog), and `finish_dialog.dart` lines that moved. `lib/features/train/.claude/rules/set-logging.md`: one row for the panel, `finish_duration_boxes` updated, `finish_dock.dart` in `paths:`. `docs/naming_conventions.md`: "finish panel", "fixed FINISH".
- [ ] **Step 3:** `flutter analyze --no-fatal-infos`, the pre-commit gates, then the full suite through CI on the PR (`land_pr.sh --ci-only`). `/code-review` (B-pass) on the green commit. Plan-review record `docs/plan-reviews/finish-panel.md`.
