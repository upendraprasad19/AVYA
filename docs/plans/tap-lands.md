# A tap lands on the thing it asks for (part 1, app only)

Founder, 2026-12-31: a tap on a nudge, card, row or button must open the exact place, scrolled there, with nothing to hunt for. "Applicable throughout whatever we are building." Approved to build all; part 1 first.

Execution mode: inline, one worktree (`tap-lands`). No server, no migration. Session VPS 3 edits `_save` and the two pure helpers of `edit_profile_screen.dart` and merges first; this batch does not touch those.

## Ground truth

- `/profile/edit` takes no argument (`lib/core/router/app_router.dart` profile branch). The form is a lazy `ListView(children:)` in `edit_profile_screen.dart` (about line 632): a section far below is not built, so a key on it has no context.
- Reports (`reports_screen.dart` about line 426) is the same shape; the AI report block is last.
- Precedent for a one-off address: `newDietPlanAddress` (`lib/features/nutrition/services/diet_plan_address.dart`).
- `notifications_inbox` already has a `payload` jsonb column, written at `sync/sync_restore_completeness.dart:337` and read at `sync/sync_restore_completeness.dart:557`. No migration.
- `_NotificationTile` (`notifications_screen.dart:309`) has no tap. A push's `additionalData['screen']` is read only on the tap of the OS notification (`notification_inbox_service.dart:56`); the stored entry drops it.
- `PushTap.instance.tapped(screen)` + `PushTapOpener` (`lib/core/router/push_tap.dart`) already open a named screen, keep a running workout, keep typed text and keep an ended free account off the coach.

## Design

1. `lib/core/router/landing.dart`, the one place:
   - spot ids (profile field keys, so the completeness card passes `field.key`: `date_of_birth`, `height_cm`, `current_weight_kg`, `target_weight_kg`, `pace_preference`, `session_duration_minutes`, `physique_focus`, `injuries`, `body_fat_percent`; reports: `ai_report`, `weight_trend`);
   - `LandingRequest` (a notifier): `ask(spot)`, taken ONCE by the anchor of that spot, dropped after 10 s or by the next ask. No query parameter, no router change;
   - the open profile form registers its context here (beside `PushTap.typing++` / `--`);
   - `openEditProfile(router, [spot])`: ask the spot; if a form is open, NEVER navigate to the path: find its tab (`Navigator.of(formContext)` against `AppRouter.tabNavigatorKeys[i].currentState`), `goBranch(i)`, pop what lies above the form's route in that tab; typed text stays, one form. Else `push('/profile/edit')` and return its future (Progress Review awaits it; with a reused form it completes at once). BACK returns to where that form was first opened from.
   - `openReports(router, [spot])`: ask, then each caller's `go` as today.
2. `lib/shared/widgets/landing_anchor.dart`: `LandingAnchor(spot, child)`. In `initState` (Reports draws a skeleton first) and on each notification it takes a waiting request for its spot, scrolls into view after the frame (`Scrollable.ensureVisible`) and draws a foreground outline that fades after about 1.5 s. It changes no layout; inside a `Row` it sits in the `Expanded`.
3. Edit Profile and Reports wrap the spots in anchors and build all their children (`SingleChildScrollView` + `Column`, `crossAxisAlignment: stretch`). Nothing opens by itself: the AI photo estimate spends a free user's only one.
4. Callers: EVERY way into the form goes through `openEditProfile`, including the two general rows with no spot (profile "Edit Profile", settings "Profile") and `completeness_nudge.dart`'s `pushNamed('editProfile')`. With a spot: body fat card (photo variant); completeness card rows; the two Home profile cards (highest impact field); pace sheet; Body Stats EDIT (height); Progress Review EDIT PROFILE (the provider at `progress_review_inputs_provider.dart:141-143` exposes the first missing spot and `profileGap` becomes `spot != null`); supplements "date of birth" line becomes tappable. Reports with a spot: weekly report row and deep analysis card (`ai_report`), Home weight history (`weight_trend`); week recap's "Open Reports" sentence gets a button. A snackbar action captures the router before its sheet closes. "Log your weight" hints open the weight log sheet: the chart takes a callback from `home_weight_trend_card.dart:104` (the shared widget imports no feature), and `journey_timeline.dart:102` opens it too. Left out on purpose, they inform and ask for nothing single: `weekly_report_card.dart:100`, `no_gym_copy.dart:21`, `proposal_copy.dart:96`, `coach_injury_profile.dart:41`, the first-week card's tab rows. A free user's Reports with no data has no AI block: the empty state is the right place.
5. Notifications list: OUT until the founder answers. Round 1 found that nothing in the app opens `/profile/notifications`, so no user can see a row. (If it gets an entry point it also needs: no server push sends `category`, so no old row can be tapped; `PushTap.typing > 0` + the current tab makes a tap do nothing; a `screen` field through `copyWith`/`toJson`/`payload`.)
6. Also: Settings "Profile" row goes to `/profile/edit` (today `/edit-profile`, no such route); a snackbar that says "check X in Edit Profile" gets an action that goes there.

Small points from the last check: the tab keys move to a leaf file (`lib/core/router/tab_navigator_keys.dart`, `AppRouter` points at it, so `landing.dart` never imports the router); no key matches → push, never `goBranch(-1)`; the pop above the form runs after the frame, `Router.neglect`, as `TabTapHandler` does (a sheet above the form closes); the anchor calls `ensureVisualUpdate()`; the 10 s drop compares a stored time, no `Timer`; on web the rows that change from `go` to `push` are checked for refresh and browser Back.

## Tests

- A sheet above the form and a page above it: closed, text kept (mutation: drop the pop).

- `test/contracts/tap_lands_on_spot_test.dart`, on a 390x800 surface: for each spot the target is inside the viewport after the opener; with no ask the screen stays at the top; a second tap scrolls again; Reports lands when opened fresh.
- In a three-tab shell, a form opened by `push` on Profile, one pushed on Home, and a tap while on the form: each ends with ONE form, the typed text kept, the spot reached.
- Each caller: the spot it asks for.
- Source pin: no `'/profile/edit'` literal and no `'editProfile'` name outside `landing.dart` and the router.
- Mutations: drop the anchor's scroll; fire only on notification; use `go` with an open form; put `ListView` back.
- Browser check on a local rig before the code review.

## Part 2 (separate PR, app before server, each deploy its own yes)

Promotion push sends `screen`; Monday weigh-in, weekly report and plan expiry pushes get exact destinations; protein, plateau and check-in pushes put their message into the coach chat. New push names need `kPushScreens` + `PushScreen` together (`push_tap_opens_screen_test.dart`).

**Found in the browser:** a pushed form has no address, so the browser's Back did not close it. From `/profile` itself the opener uses `go` as those rows did before; from elsewhere it pushes as before.

**After the code review (replaces design 1's opener):** an open form is reused only when it is on screen, or has unsaved changes and the stored profile has not moved since it opened (an untouched one holds old values its SAVE would write back); nothing above a form is closed; a request names the one form that may take it, or the older ones that may not; one call per frame.
