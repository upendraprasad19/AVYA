# A visible way out of every form sheet

Founder, 2026-12-31: the body measurements sheet shows no close or back control; "check every other pop-up form for the same missing way out" (approved). Audit of `ed696a8cd`: about 37 sheets that hold typed input or can fill the screen show no close control. No shared header or close button exists.

Execution mode: inline, one worktree (`sheet-close`). App only. The first commit of the branch (soft tint of a landed spot) is separate and approved.

## Design

1. `lib/shared/widgets/sheet_top_bar.dart`, `SheetTopBar({bool busy = false})`: one 44 px row, the drag handle centred (the look of `SheetHandle`), a close ✕ at the right (44x44, tooltip and semantics "Close"). It calls `Navigator.maybePop`, so it gives the caller exactly what a swipe down or a tap outside gives today, and a `PopScope` is honoured. `busy: true` disables it.
2. Each listed sheet replaces its own drawn handle with the bar (or gains the bar at the top). Where the content scrolls and can pass the screen height, the bar is OUTSIDE the scroll view, so it never scrolls away.
3. Sheets with a write or a paid call in flight pass their flag to `busy`.
4. Listed (typed input): body measurements, log today's workout, create/edit custom exercise, edit macros, coach draft edit sets, AI result edit food, log weight, set water target, log sleep, save as template, coach form, search any food, portion, add exercise (template), add exercise (workout). Listed (tall): exercise picture and cues, achievements, health sync, rank service record, all exercise PRs, compass tools, workout day preview, history day, diet swap, day detail, move meal, subscription, PRO "Beyond Phase I", PR trend, hold week, avatar photo viewer (a ✕ over the photo).
5. Left as they are: short option menus (a tap outside is obvious); sheets that already show Cancel / Close / ✕ / a "not now" button; the blocking "sending" dialog of sign out.
5a. "Run again or fresh orders" gets the bar too: the founder decided on 2026-12-31 that closing it does nothing (`graduation_screen._onPro` returns on a null choice; before, null built fresh orders).
6. No discard question is added: a ✕ discards what a swipe discards today.
7. If `CreateCustomExerciseSheet` is covered by the keyboard from the two openers that add no inset (`your_exercises_section.dart`, `swap_sheets.dart`), the sheet pads for the keyboard itself.

## Tests

- The bar: ✕ closes with a null result; `busy` disables it.
- Real body measurements sheet at 390x800 with its full content: the ✕ is on screen after scrolling to the end.
- Ratchet: every file in `lib/` that opens a sheet is in exactly one list (has the bar, has its own button, short menu, excluded with a reason), so a new sheet must choose.
- Every existing test that names a touched file; large text with the three real fonts.
- Mutations: drop `busy`; put the bar inside the scroll view of the measurements sheet; remove the bar from one listed sheet.
- Browser check of the measurements, workout log and custom exercise sheets before the code review.
