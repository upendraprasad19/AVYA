# A visible way out of every pop-up sheet

Founder, 2026-12-31: the body measurements sheet shows no close or back control; "check every other pop-up form for the same missing way out" (approved). No shared close control exists.

Execution mode: inline, one worktree (`sheet-close`). App only. The earlier commits of the branch (soft tint of a landed spot; closing the run-again question builds nothing) are separate and approved.

Split after review round 2 (too large to converge as one): **part 1** = the forms a person types into (this plan's scope, one PR); **part 2** = the read-or-choose sheets, its own plan and review, next, in this session. Part 2's open review findings are listed at the end so none is lost.

## Design (part 1)

1. `lib/shared/widgets/sheet_top_bar.dart`, `SheetTopBar({bool busy = false})`: one 44 px row, the drag handle centred (the look of `SheetHandle`, which stays unchanged), a close ✕ at the right (44x44, tooltip "Close"). It calls `Navigator.maybePop`: the caller gets exactly what a swipe down gives today, and `PopScope` is honoured. `busy: true` disables it.
2. Each sheet below replaces its drawn handle with the bar, or gains it at the top.
3. Every `isScrollControlled` opener of these sheets passes `useSafeArea: true` (measured: without it a full-height sheet starts at y=0 under a 47 px bar).
4. The bar is outside the scroll view, so it never scrolls away.
5. No content is pushed off: log sleep and coach draft edit sets become `isScrollControlled` with a scrolling body; save as template and AI result edit food (already scroll-controlled) gain the scrolling body. Log weight keeps its conditional scroll view (two tests require none when both extras are off): the bar is a sibling, in a `Column(mainAxisSize: min)` with the body in a `Flexible`.
6. Busy: body measurements and custom exercise set `_saving` with `setState`; log weight gains the same flag. The others write synchronously (log today's workout, edit macros, sleep) or return a value to the caller.
7. Keyboard (existing fault): a page inside the tabs reads `viewInsets` 0 (measured), the sheet reads 320. Each sheet here reads the inset from its own context, and an opener that pads with an outer context stops padding (never both). Sites: `your_exercises_section.dart` (81, 111), `swap_sheets.dart:168`, `edit_macros_sheet.dart:145`, `ai_breakdown_card.dart:363`, `template_builder_screen.dart:648`, `exercise_picker_sheet.dart:123`. In the custom exercise sheet the inset `Padding` wraps the 0.85-height `Container` (it does not go inside it). Each opener kind gets a widget test from a page inside a `Scaffold` with a keyboard inset.
8. No discard question: a ✕ discards what a swipe discards today.

## Sheets in part 1

Body measurements; log today's workout (bar at `build` level so loading and empty states get it; the duplicate CLOSE goes); create/edit custom exercise; edit macros; coach draft edit sets; AI result edit food; log weight; set water target; log sleep; save as template; coach form; search any food; portion; add exercise (template builder); add exercise (workout).

Added by the code review: the coach swap sheet (sheet 16); the two exercise search sheets pad for the keyboard; `ScrollWhenShort` for sheets whose fixed rows can exceed a short phone.

## Tests

- The bar: ✕ closes with a null result; `busy` disables it.
- Body measurements opened through its real opener at 360x640, top padding 47 set on `tester.view`, text scale 2.0: scroll to the end; the offset moved and the ✕ rect did not; the ✕ is below the padding.
- A held save on EACH of measurements, custom exercise and log weight: the ✕ is disabled.
- A table test over the part-1 sheets, naming each sheet's class and EVERY opener of it (custom exercise has five, log weight two, one of them in `rest_day_sheet.dart`): the class body (with its State) contains `SheetTopBar`, and each opener has `useSafeArea: true` when `isScrollControlled`. Save as template and AI result edit food are built inline today: each is extracted into a small widget so the test can name it and it reads its own keyboard inset.
- The four sheets of item 5 opened through their real openers at 360x640, text scale 2.0, three real fonts: no overflow.
- Every existing test naming a touched file.
- Mutations (run): drop `busy` on each of the three; put the measurements bar inside the scroll view; drop `useSafeArea` on one opener; remove one sheet's bar; restore one outer-context inset.
- Browser check of the measurements, workout log and custom exercise sheets before the code review.

## Part 2 (own plan, next)

Read-or-choose sheets: exercise picture and cues, achievements, health sync, rank record, all PRs, compass tools, day preview, history day, diet swap, day detail, move meal, move day, workout receipt, workout time, both subscription sheets, Beyond Phase I, PR trend, hold week, log water, day-swap picker, streak explainer, schedule date picker, rest day, progress baseline and comparison, goal projection, rank detail, badges (two), meal day picker, run-again question, proposal reason sheet; the avatar viewer. Ratchet over every sheet call site.

Round 2 findings part 2 must answer: five capped sheets with no scroll view (streak explainer, goal projection, rank detail, locked badge, progress baseline) need `isScrollControlled` + a scrolling body; the proposal reason sheet (`proposal_card.dart:81`) has no way out; `SwapPickerSheet` needs `busy: _swapping`; health sync's bar goes above the scroll view in a `mainAxisSize.min` column; remove `showDragHandle: true` on the two progress sheets; ratchet rows name sheet classes, not files; workout receipt is transparent; only rank record and compass tools have their header inside the controller's list.
