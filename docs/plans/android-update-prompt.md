# Android: a version too old for our servers must be updated (OI-668, the floor)

Founder, 2027-01-01: approved the scope and the words of the screen. This plan is the must-update screen alone. Google's own update pop-up is the other half of OI-668 and has its own plan, `docs/plans/play-update-prompt.md`, built right after this one on its own branch: review 1 of the joint plan found that most risks sat in Google's plugin, which this half does not need.
Execution mode: inline, one worktree (`android-update-prompt`). Tier L (new table, start path). The migration apply needs the founder's own go.

## What is there today

- Nothing on the server or in the app knows a minimum version. The app's own build number is the part after `+` in `AppConstants.appVersion`; `scripts/check_app_version_matches_pubspec.dart` keeps it equal to `pubspec.yaml`, from which Gradle takes `versionCode` (`android/app/build.gradle.kts:40`).
- `MaterialApp.router(builder:)` (`lib/app.dart:216`) wraps the Navigator, so what it draws lies over every page, sheet, dialog and SnackBar. It is outside the Router: a `PopScope` there does nothing.
- Android Back asks the `WidgetsBindingObserver`s in the order they registered (`handlePopRoute`); the router's registers when the Router first builds.
- A request that is not marked background goes straight through the `RequestGate`.

## Design

1. **Table `public.app_version_policy`**: `platform text primary key check (platform in ('android', 'android_test'))`, `min_supported_build integer not null default 0`, `latest_published_build integer not null default 0`, `check (min_supported_build between 0 and latest_published_build)`. Two rows, 0 and 0: `android_test` is read only by a build made with `--dart-define=VERSION_FLOOR_ROW=android_test` (a normal `/build-apk` build otherwise); every other build reads `android`. So the whole path from the row to the screen is seen on a phone without touching a user. The second number exists for the check only: nobody can require a version without first writing down that it is out.
   - Privileges as migration 240: revoke everything from PUBLIC, anon, authenticated and service_role, then `GRANT SELECT` to anon and authenticated (it is asked before sign-in and holds nothing private), the loop that proves each privilege. RLS on, one SELECT policy. No function: a closed table behind a function would hide a number that is public anyway.
   - Draft `supabase/local/drafts/app_version_policy.sql`, rehearsal `test/sql/`; number, ledger, column snapshot and structure at the apply.
   - Only the dashboard or SQL as `postgres` writes it. The off switch is `min_supported_build = 0`: it reaches every phone at its next look.
2. **`lib/core/services/version_floor.dart`**, `VersionFloor extends ChangeNotifier`, ANDROID ONLY (`!kIsWeb && defaultTargetPlatform == android`).
   - It reads with `dio` (the app's HTTP client) from `/rest/v1/app_version_policy` with the public key and nothing else, never the signed-in client: an expired session would get a 401 and slip past, and a hung `Supabase.initialize` must not stop it.
   - `check()`: from `_ICanBeFitterAppState.initState` (not awaited), on resume, and every hour while the app is in front (one timer, stopped in the background). At most once in ten minutes, one at a time, 5 s limit.
   - `tooOld` = own number known, answer read, floor > own. FAIL OPEN: no answer, junk, unknown own number = open; no row and no table (404) count as 0, so a rule that is gone frees a phone that shows the screen. An answer that says "fine" takes the screen away again; NO answer leaves things as they are in this run. Nothing is kept on the phone: without a network nobody can update, so yesterday's answer must not lock.
3. **`MustUpdateGate`** in the builder, always there from the first build (a fixed `Stack`, the app always its first child), so the app below is never built anew when the screen comes or goes. It lies inside `MobileFrame`'s child, and the screen brings its own `Material` (there is no Scaffold, Overlay or tooltip up there).
   - Shows `MustUpdateScreen` when `tooOld` and no workout is running: `activeWorkoutProvider.hasInProgressSession && !isPaused` (`train_provider.dart:1961`, `:2238`) waits until it is finished, stopped or paused. The gate asks `ref.exists(activeWorkoutProvider)` first and never creates it: built before the user's boxes are open it would keep an empty state for the whole run, and a workout that runs in this process has created it. While it waits it watches the state, which ticks every second. A workout only found in the store after a start is paused, so it does not wait; it stays in the store. The finish screen of that workout is covered too; the workout is saved by then.
   - Under it: focus and keyboard are dropped when it appears, then `ExcludeFocus`, `ExcludeSemantics`, `AbsorbPointer`. The app goes on running, so it still sends what the server takes.
   - Back: an observer registered in `_ICanBeFitterAppState.initState`, before the Router exists. While the screen is up it answers `true` and calls `SystemNavigator.pop()`. That ends the activity: what was being sent is sent at the next start, as after any close. On Android 16 (we target 36) the system itself leaves the app from a first page and asks nobody, which is the same for the user; from a pushed page it asks.
   - It covers sign-in too: an old version cannot sign in to a server it no longer fits.
4. **`UPDATE`** opens the app's page on Play: `market://details?id=com.icanbefitter.icanbefitter`, else `AppConstants`' https address. No plugin: Google's full-screen flow has states that survive neither a killed process nor a turned phone, and saves one tap. If neither opens, a line says `Open the Play Store and search for AVYA.` The button is never locked.
5. **Words** as approved: `Time for an update` / `This version of AVYA no longer works with our servers. Update to carry on. It takes about a minute.` / `Your logs are safe.` / `UPDATE`. The logs: an update from Play keeps the app's storage, so what waits there is sent by the new version. The other sentence is true because of rule 6.
6. **`docs/operations/VERSION_FLOOR.md`**: the floor of `android` stays 0 until the store launch (before it, testers have APKs signed otherwise: Play cannot update those, and removing one deletes unsent logs); raise it only when a server change really breaks older builds; only to a build at 100% on Play; first `latest_published_build`, then the floor; a new version must keep reading what an old one left unsent; how to take it back.
7. One telemetry event `version_floor_shown` (own, floor), once per start.

## Tests

- `version_floor_test.dart`: above, equal, below; every fail-open case; lowered again; no answer after "too old" keeps it; ten minutes, one hour, stopped in the background; never on web or iOS; the row's name is `android` without the define.
- `must_update_gate_test.dart` with the app's real go_router shape: over a pushed page, a sheet, a dialog; the state of the page below survives coming and going; Back with a page pushed leaves that page where it is and leaves the app; without the screen Back works as before; focus dropped; a running workout waits, then the screen comes; a paused one does not wait; UPDATE: market, else https, else the line, and it works twice; words; 320 wide at text 2.0.
- SQL in local docker: anon and signed-in read, nobody writes, the check refuses a floor above the published number, a second run changes nothing.
- Mutations: `>=`; the test row by default; no platform gate; answer kept on the phone; screen built as another tree; Back observer dropped; workout wait dropped; focus not dropped.
- Cold start with a stored workout and a floor above: the screen shows, and after the floor is lowered the workout is still offered. The read carries the public key and no user token. A start that hangs still asks.
- On a phone, founder: a build with the define, the `android_test` row raised, the screen, Back, UPDATE, the row back to 0, the screen gone.

## Review 1 (2027-01-01, of the joint plan)

Not converged. Folded: Back; no plugin in this half; the fixed tree; keyboard; Android only; the published number as a guard; privileges; the hourly look; where the workout state is read. Not taken: a second on/off flag (0 is off), `package_info_plus` (a gate already keeps the number equal).

## Review 2 (2027-01-01)

Not converged. Folded: a row of its own for the test build (the debug trigger could not be installed); 0 until the store launch; reading without the user's session; never creating the workout provider; `Material`; Back told as it is. `updated_at` is gone (nobody would write it).

## Review 3 (2027-01-01, the changes of review 2 only)

One P1, three P2, folded: the test build is an ordinary build with a define, not another flavor (nothing here builds that one for release); `dio` instead of a second client; which row is read is one constant. A workout provider that appears while the screen shows is a paused one: the screen stays. No open finding.

## Code review (2027-01-01)

No P0. Folded: a deleted row or table opens a locked phone; one HTTP client with limits of its own; what happens when the screen appears runs after the frame; the rehearsal's first check could not fail; three lines in the instructions. Left: `isPaused` without a notice (it is only ever set together with a new state, `train_provider.dart:2230`); no guard against publishing the test build (it cannot lock anybody).
