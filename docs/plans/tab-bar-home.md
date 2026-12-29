# Plan v3: a bottom-bar tap shows the tab's first screen

Branch `tab-bar-home`. Founder brainstorm and go, 2026-12-29.

## Founder rules

1. Tapping another tab shows that tab's first screen.
2. Unless that tab holds unfinished work (a running workout, a half-filled
   form): then it is shown as it was left.
3. Tapping the current tab goes to the first screen, asking before a form's
   changes are discarded. A running workout is not lost by leaving its screen
   (`activeWorkoutProvider`, `train_provider.dart:3350`; Train shows RESUME).

## Today (cause)

`_MainShell` (`lib/core/router/app_router.dart:961-981`) calls
`goBranch(index, initialLocation: index == currentIndex)`. Another tab is
restored as left. A re-tap goes to the initial location, but a route pushed with
the raw `Navigator` (branch navigator) is pageless and survives a `go` to the
same location (`PhotoTimelineViewer`, `home_weight_trend_card.dart:123`).

## Why v2 (review round 1)

Closing every route runs its "dismissed" code: the readiness sheet would start a
workout (`readiness_sheet.dart:63-67`) and the advance-choice sheet would
advance the phase (`graduation_screen.dart:383`). A list of "unfinished" holders
cannot be complete (the reviewer found eleven missing). So v2 is **opt-in**:
only what is marked view-only is ever closed. A forgotten mark keeps today's
behaviour and can lose nothing.

## Design

1. Each `StatefulShellBranch` gets a `navigatorKey`.
2. `lib/core/router/tab_reset.dart`: `ViewOnlyRoute(child)` records
   `ModalRoute.of(context)` in an `Expando`. It goes inside the builder of every
   view-only page and pushed route.
3. Tap on ANOTHER tab `index`: `goBranch(index)` FIRST, then in a post-frame
   callback `popUntil((r) => r.isFirst || !isViewOnly(r))` on that branch's
   navigator. Never pop an offstage branch: go_router removes the match from the
   current branch's list only, so a popped page stays in the target's saved
   list, its button goes dead and a later back throws (review round 2, P0).
4. Tap on the CURRENT tab: if any form page in that branch reports unsaved
   changes, show "Discard changes?" (cancel = nothing). Otherwise `popUntil`
   as above, then `goBranch(index, initialLocation: true)`, which is today's
   behaviour; nothing that closes today stays open.
5. View-only list (no typing, no side effect when closed): photo timeline
   viewer, then-vs-now screen, avatar full screen, chat image viewer, credits,
   nutrition history, reports, rank ladder, roadmap, workout preview, captain's
   log, progress review and its list, progress comparison and its two sheets,
   photos hub, saved coach photos, notifications inbox, PR trend and all-PRs
   sheets, history day sheet, day detail sheet, pace detail sheet, rank service
   record sheet, achievements sheet, badge sheets, streak explainer, exercise
   plate sheet. Each is opened and checked at build time; one that fails the
   criterion is left unmarked.
   NOT view-only: exercise media viewer (holds set inputs), settings (its
   sign-out continues only while mounted).
6. Unsaved changes: `UnsavedChanges(isUnsaved:)` in `EditProfileScreen`,
   `TemplateBuilderScreen`, `DietPlanScreen`, read at tap time.

## Not in scope

A "discard?" question on the back button (none today).

## Tests

`test/contracts/tab_bar_home_behavioral_test.dart`, a real
`StatefulShellRoute` with `MainNavigationBar` and the production handler: for a
`go` page and a `push` page, switch away and back, then assert the router URI,
that the same button opens it again, and that back works; pageless viewer closed
on switch and re-tap; unmarked sheet survives a switch with its future
incomplete; view-only above a form closes only the top; dirty form survives a
switch and asks on re-tap; unmarked page survives a switch and leaves on re-tap;
unbuilt branch does not throw. A presence test lists every `ViewOnlyRoute` user.
Mutations: swap the order in step 3, drop `!isViewOnly`, drop the confirm.

## Writers / readers

No Hive or cloud change. In memory only: writer `ViewOnlyRoute` /
`UnsavedChanges`, reader the tap handler.
