# A close button on the sheets you read or choose from (part 2)

Founder, 2026-12-31: "check every other pop-up form for the same missing way out" (approved). Part 1 (the sixteen sheets a person types into) is live (PR 765, `docs/plans/sheet-close.md`).

Execution mode: inline, one worktree (`sheet-close-2`). App only.

## Design

1. **One frame, `SheetFrame`** (in `lib/shared/widgets/sheet_top_bar.dart`): `Column(mainAxisSize: min, stretch, [SheetTopBar(busy), Flexible(body)])`, with `scrolls: true` (default) wrapping the body in a `SingleChildScrollView`. The bar never scrolls away and a tall body never overflows, whatever the cap. A listed sheet hands its current content to the frame, drops its drawn handle and its own outer scroll view. `scrolls: false` is for a body with its own vertical list or its own scroll with pinned actions: **all PRs, day preview, workout time list, day detail, diet swap, workout receipt**. Every other frame sheet is `scrolls: true`. Diet swap keeps its 0.8 cap outside the frame; workout receipt keeps its inner `Flexible(SingleChildScrollView(card))`, so the actions stay in view; day preview and all PRs get `ScrollWhenShort` around the frame with `minHeight: 260 * MediaQuery.textScalerOf(context).scale(14) / 14` (below the initial sheet height at normal text, so nothing changes there).
2. `SheetTopBar` gains an optional `background` and `handle: false` (move meal, which cannot be dragged).
3. Every `isScrollControlled` opener of a listed sheet passes `useSafeArea: true`. Manage subscription (`profile/screen.dart:217`) becomes `isScrollControlled`.
4. Day detail (`scrolls: false`), inside its 0.6 `ConstrainedBox`: bar, then `Flexible(SingleChildScrollView(header + rest or workout body))` with the workout list drawn in full (no list of its own), then the footer (START / VIEW CARD and its hint) pinned. No minimum height and no `ScrollWhenShort`: the fixed rows are only the bar and the footer.
5. Rank service record and compass tools (Draggable, header inside the controller's list): `CustomScrollView(controller:)` with the bar as a pinned `SliverPersistentHeader` painted `AppColors.bg`, so dragging still expands the sheet. All PRs and day preview keep the bar outside the list.
6. Busy: day-swap picker `_swapping`, move meal `_busy`, move day `_moving` (each rebuilds when it sets it). The spent state is `DaySwapSpentSheet`, also shown by the swap confirm: the bar goes inside that class; its own CLOSE stays (a copy test pins it).
7. Health sync: the frame goes inside the sheet's `Container` around the card. `test/widgets/new_user_walk_details_test.dart` ("the health sheet is as tall as its card") has its chrome bound raised to the new height, its `< 600` check kept.
8. The two progress sheets lose `showDragHandle: true`. Workout receipt: the bar is painted solid, outside the `RepaintBoundary`, and its own `DISMISS` button under the actions goes (one way out); the two tests in `test/contracts/web_check_screens_test.dart` that find it (solid panel; the actions at 320x568, text 3) move to `AMEND LOG` or the send button, their overflow assertion kept. Badge share keeps its `RepaintBoundary` inside the scroll view.
9. PRO subscription: the frame goes in the modal builder (`profile_content.dart:~191`), not in `_buildSubscriptionSection`, which is also drawn inline. Achievements: in the builder in `slim_achievements_card.dart`, not in `BadgesGrid`. Workout time list: `scrolls: false`, so `_TimeList`'s `LayoutBuilder` still measures only the list.
10. **The paywall** shows its "maybe later" only at the bottom of a long scroll: all three bodies (web, Play, neutral) get the bar outside their scroll view and `useSafeArea: true`. The existing button stays.
11. Invite friends: its own ✕ is missing while loading: the header row moves above the loading branch.
12. The avatar photo viewer (a route) gets a close button inside a `SafeArea`.

## Sheets that get the bar

Exercise picture and cues; achievements; health sync; rank service record; all exercise PRs; compass tools; workout day preview; history day; diet swap; day detail; move meal (cannot be dragged); move day; workout receipt; workout time list; subscription (`profile_content.dart`, `profile/screen.dart`); PRO "Beyond Phase I"; PR trend; hold week; log water; day-swap picker; streak explainer; schedule-template date picker; rest day; progress baseline and comparison; goal projection; rank detail; locked badge and badge share; meal day picker; run again or fresh orders; proposal reason sheet (`proposal_card.dart:81`, a null result already means no decision); the paywall (item 10).

## Left as they are

Short option menus (a tap outside is obvious): nutrition row actions and its delete confirm (has CANCEL), meal type, avatar menu, photo source and pose menus, scan source, media picker. Sheets that already show their own way out: custom food, barcode, hydration, log food, forgot password, free review ("no" button), first week, referral, invite (item 11), swap exercise in an active workout, tool confirm, edit workout log, swap confirm. Readiness: no ✕ on purpose, because closing it starts the workout (a tap outside does the same today). The blocking "sending" dialog of sign out. Dialogs have buttons.

## Tests

- **Call-site ratchet:** every `showModalBottomSheet` / `showWardSheet` call in `lib/` is one row (file + a needle in the call), classed `bar`, `own`, `menu` or `blocking`. An unclassified new call fails. Each `bar` row names its sheet class or method, whose body contains `SheetFrame(` or `SheetTopBar(`; files with two sheets are checked per class. Every `bar` row that is `isScrollControlled` has `useSafeArea: true`, and rows that must be scroll-controlled say so.
- `SheetFrame`: with a 2000 px body under the 9/16 cap, no overflow, the bar stays, the body scrolls.
- **Small phone, 360x568, text 2.0, real fonts, worst state:** every sheet that can be built from a public widget or opener is opened and must not overflow, seeded with its longest state (completed day, PR trend with data, seven-day hold, six swap targets, free streak). BUILT (narrower than first planned): rendered at that size are day detail (rest, completed, done outside the app), the workout receipt, the streak explainer, compass tools, rank service record, diet swap, proposal reason and PR trend with data (in `pr_trend_widgets_test.dart`); the seven-day hold and the six swap targets have no small-phone case of their own and rest on the frame test and the ratchet. Private ones are reached through their real screen where an existing test already pumps it; the rest are covered by the frame test and the ratchet.
- No nested scroll (nothing overflows, so these need their own tests): diet swap with many alternatives, where dragging the list reveals "Search any food"; a long workout receipt shows `AMEND LOG` without scrolling; day detail on a rest day and on a completed day (and "marked done outside the app", the tallest footer) at 360x568 text 2.0; at 360x568 text 1.0 with a long exercise list, START WORKOUT is on screen without scrolling.
- `DaySwapSpentSheet` has no opener: its own widget test that the bar is there.
- Held write: swap picker, move meal, move day show the ✕ disabled.
- Every existing test naming a touched file (finders for "the first InkWell / button" target the list).
- Mutations (run): remove one bar in a two-sheet file; drop `useSafeArea` on one opener; drop `busy` on the swap picker; set `scrolls: false` on one tall sheet; add an unclassified `showModalBottomSheet`.
- Browser check of three sheets before the code review.
