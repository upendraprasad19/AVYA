# Finish panel: design

Status: approved by the founder on 2026-12-27. Plan: `docs/superpowers/plans/2026-12-27-workout-finish-panel.md`.
Mock-up (local, not in git): `docs/mockups/2026-12-27-workout-finish-options-v3.html`, option A.

## Intent and why

After the last set the app only says "logged". FINISH WORKOUT sits at the end of a long list, so the user must know to scroll down to it. The app should say that everything is logged and offer the next step.

## Goals

- When every exercise is logged, a panel opens by itself at the bottom: complete, add an exercise, or not yet.
- From then on the user never has to scroll to find FINISH in that workout.
- One step to complete: no second pop-up after the panel.

## Non-goals

- The gym-closed day. The streak freeze covers it (founder, 2026-12-25).
- Opening the share card by itself, or any change to the "Workout Complete!" screen.
- Saving sets while the workout runs. Separate work, see the end.
- The old per-set mode (`enable_log_exercise_button` off). It stays exactly as it is.

## Anti-goals

- It never completes a workout by itself.
- It never blocks the list: a set can still be scrolled to and fixed while the panel is open.
- It does not nag: after "Not yet" it opens by itself again only when an exercise is logged or removed and everything is logged again.

## Behaviour

1. **Opens** about a second after a LOG that leaves every exercise logged, in any order. The panel sits under the list, which gets shorter; nothing is dimmed.
2. **Shows** "All sets logged.", sets and total kg, the duration boxes, COMPLETE WORKOUT, + ADD EXERCISE, Not yet.
3. **Complete workout** saves straight away and leads to today's "Workout Complete!" screen with SHARE YOUR SESSION.
4. **Duration** is the time at the last logged set, not at the tap. It stays editable, with today's rules: an unreadable time disables COMPLETE and says why. Time spent on a cool-down after the last set is therefore not counted unless the user changes it.
5. **Not yet** shrinks the panel to a FINISH WORKOUT button fixed at the bottom. Tapping it opens the panel again.
6. **Add exercise**, then:
   - the list is closed without a pick: the panel is back;
   - an exercise is added: the fixed FINISH button shows. Tapping it opens today's "Complete Workout?" dialog, which names what is not logged;
   - the added exercise is logged, or removed: the panel opens again.
7. **Re-opening a set** (UNDO, or a tap on LOGGED) closes the panel. The fixed FINISH button stays.
8. **Before everything has been logged once**, FINISH stays at the end of the list and opens today's dialog, as now. This is also the way out when an exercise is skipped.
9. FINISH shows in one place at a time: at the end of the list, or fixed at the bottom.

## Edge cases

- **Nothing new to save** (everything was logged in chat): the panel does not open. Today's dialog explains it.
- **Keyboard open for a set's box**: the panel and the fixed button hide until it closes. They stay for the panel's own duration boxes.
- **The full-screen exercise viewer is open** at the last LOG: the panel is there when the viewer closes.
- **Leaving the screen and coming back** with everything logged: the fixed FINISH button shows, and the duration still counts to the last set.
- **Move mode or superset pairing is active**: the panel waits until it ends.
- **Review of a saved workout**: no panel and no fixed button.
- **Small phones and the largest font**: the panel scrolls inside itself and never takes more than about half of the screen.

## One difference from the mock-up

The mock-up put UNDO on the panel, because it drew the app's UNDO message at the bottom. In the app that message shows at the TOP of the list (`log_undo_toast.dart`), so the panel does not cover it. A second UNDO is not needed and is left out.

## Approaches considered

| | Trade-off |
|---|---|
| **Finish panel (chosen)** | Opens by itself and keeps the list usable. Takes part of the screen at the end. |
| Pop-up sheet | Hardest to miss, but blocks the list and the UNDO message. |
| Always-on bar | No pop-up, but takes space for the whole workout. |

## Constraints

- One save path: the panel and the dialog share the duration check, the "is there still something to save" re-check, and the order of steps in `finish_dialog.dart`. No second copy.
- "Everything logged" is the existing `allExercisesLogged`; sets come from `workingSetCounts`.
- "All logged once" and the time of the last set live with the workout session, not the screen, so leaving and returning keeps them. They are not stored on the phone.
- New words go in `wardroom_copy.dart`. Wardroom colours and fonts.
- Tests drive the real screen through every line of Behaviour and Edge cases.

## Left to the builder

Animation, exact heights, and whether the panel is its own file. More than two product files change, so this takes the full plan review (M tier). The founder checks it on a phone after the next build.

## Separate work found on the way

Logged sets are held in memory and written to the workout history only by COMPLETE (`completeWorkout`). If the phone closes the app before that, the workout is lost. Read in the code, not reproduced on a phone.
