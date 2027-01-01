# Web: a bar that says a new version is ready

Founder, 2026-12-31: an open Safari tab kept showing yesterday's app after a release ("I don't have an option of going back?": the fix was live, the tab was old). Approved in chat ("Ok") with this look: one line above the bottom tabs, `A new version is ready.  Refresh  x`; never reloads by itself; hidden during a workout or while a sheet is open; the x hides it until the next day.
Execution mode: inline, one worktree (`web-update-bar`). Tier M. Web only: Android gets its own prompt (OI-668, not in this change). No server, schema or migration.

## What is there today

- `https://app.icanbefitter.com/version.json` says build 54 for every release (`pubspec.yaml` moves only with an APK), so it cannot tell two web releases apart. All files are served `max-age=0, must-revalidate`; the service worker unregisters itself. So a reload always gets the new version; only an OPEN tab is old.
- `vercel.json` rewrites an unknown path to `index.html`: a missing marker file answers 200 with HTML.
- `reloadPage()` (`lib/core/services/page_reload_web.dart`) reloads; `package:http` is banned in `lib/` (`check_no_http_package.dart`).
- `watchAppShown` (`app_on_screen_web.dart`) takes ONE listener and `OpenDayRecorder` has it.
- Sheets open on the TAB's navigator, so the tab bar stays visible under them (the founder's screenshot).

## Design

1. **Build marker, `scripts/vercel_build.sh`:** `WEB_BUILD_ID` = the first 16 hex digits of a sha256 over the `sha256sum` lines (hash AND path), in path order (`find -print0 | LC_ALL=C sort -z | xargs -0 sha256sum`), of every file in `lib web assets pubspec.yaml pubspec.lock scripts/vercel_build.sh` (`LC_ALL=C`), taken before `flutter pub get`. Passed as `--dart-define=WEB_BUILD_ID=...`, and after the build written to `build/web/build_id.json` as `{"id":"..."}`. Content, not the commit: a merge that changes only docs, tests or server code shows nobody a bar. A version bump does show one: it changes `lib/core/constants/app_constants.dart` and the version the app displays. The new lines read no environment variable (`spawn_env_manifest_test.dart` counts them for this script) and leave the `FLUTTER_VERSION=` line alone (`check_ci_flutter_version.dart`).
2. **`lib/core/services/web_update.dart`**, `WebUpdate extends ChangeNotifier`: `available` (bool), `check()`, `dismiss()`.
   - `buildIdFrom(String body)` (pure): the id when the body is a JSON object with a 16-hex `id`, else null (HTML, empty, other shapes).
   - `check()`: nothing without a compiled id (local runs, Android, tests), while one is running, within 5 minutes of the last answered one or 1 minute of a failed one, or once `available`. Reads the marker through a stub / web pair (`web_update_fetch_stub.dart`, `_web.dart`: JS `fetch('/build_id.json', {cache: 'no-store'})`, 10 s limit). A failure of any kind = no news, no telemetry (offline is normal). Different id = `available`.
   - `dismiss()`: `configBox['web_update_dismissed_on'] = istTodayStr()`; the bar shows only when that is not today. Device-level, so it goes on `UserConfigMigrator._intentionallyShared`.
3. **When:** on the first build of the shell and on `AppLifecycleState.resumed` (own `WidgetsBindingObserver`; Flutter web sends it on focus and on visibilitychange, engine `app_lifecycle_state.dart`), and whenever something opens or closes on a tab (the observer of 4), so a tab that is never hidden asks too. No timer: a page nobody touches learns nothing.
4. **`lib/core/router/open_on_tabs.dart`:** `anyOpenOnTabs()` asks the five `appTabNavigatorKeys` for `currentState?.canPop()`; nothing is counted, so nothing can stay wrong after a sign-out with a sheet open. A `NavigatorObserver` per `StatefulShellBranch` only says "look again", once, AFTER the frame (its callbacks run while the navigator builds). The bar reads the answer when it builds, and again on the tap. Any tab, not only the shown one: a workout or a half-filled sheet behind another tab dies with a reload too.
5. **`lib/shared/widgets/web_update_bar.dart`** (`WebUpdateBar`), in `_MainShell`: `bottomNavigationBar: Column(min)[WebUpdateBar, MainNavigationBar]`. Zero height unless ALL hold: `available`; not dismissed today; nothing open on a tab; keyboard closed; nothing under way: `sendMessageProvider`, `aiAnalysingProvider`, `scanMealProvider.isScanning`, `cartAuditorProvider.isAnalysing`.
   - What merely LIES there unsaved does not hide the bar (a cart result stays until it is closed by hand, and would hide it for days): the TAP asks first. It asks when `aiBreakdownProvider`, a scan or cart `result` or `workoutDraftProvider` is set, or `UnsavedWork` says so, or the tree holds a non-empty `EditableText` (coach message, food text; with nothing open only first screens are left, and none of them prefills a field). `Refresh now?` / `Anything you have not saved will be lost.` / `Not now` `Refresh`. Otherwise it reloads at once. After the question everything of 5 is checked once more.
   - Web payment: the checkout covers the whole page. After it, the page itself holds the only backup if the webhook is late (`_pollAndActivate`, `verify-payment`, the retries), so the bar is hidden while `SubscriptionService.isPaymentInFlight` (it ends by itself after `kPaymentGraceWindow`, also when an earlier reload killed the wait). That getter tells nobody when it changes: the bar watches `subscriptionInfoProvider`, which a payment invalidates, and the tap looks at every condition of 5 FIRST: one that no longer holds hides the bar and nothing reloads.
   - A coach photo upload and the coach's dictation (its field is not mounted while the mic is on) are private flags of the screen: `UnsavedWork(isUnsaved: ..., child)` (`lib/core/router/unsaved_work.dart`, a small register read at tap time) wraps the coach screen's body and makes the tap ask. Dictated food words are in their field, read-only while the mic is on, so the walk counts read-only fields too.
   - Accepted: the missed-question card on Home goes back to its first question (two taps; each answer is stored as it is given, typed words make the tap ask); a plan being generated starts again on the next load.
   - Look: card colour, hairline on top, refresh icon, text dim, `Refresh` gold, x; both targets 44 high; long text wraps at large system text. Copy in `lib/core/copy/web_update_copy.dart`.
6. The widget takes `reload` and the `WebUpdate` as parameters for tests; in the app `reloadPage` and the singleton.

Kill switch: none; the way back is a revert (web, minutes). An empty id switches it all off.

## Not in this change

Android and iOS (OI-668). Tabs opened before this release never get a bar until they are reloaded once. A redeploy that changes only the Vercel environment values has the same id and shows no bar.

## Tests

- `test/services/web_update_test.dart`: marker parsing (HTML, bad JSON, wrong shape); same id = nothing; other id = available; failure = nothing and the next check still runs; 5-minute limit; no compiled id = no fetch; dismissed today vs yesterday (IST).
- `test/widgets/web_update_bar_test.dart` with real navigators: shown on an idle tab; hidden with a sheet on the shown tab, with a page on ANOTHER tab, with the keyboard, with each call under way; each unsaved result asks on the tap; a sheet open while the shell is torn down and built again does not keep the bar away; a push during a build throws nothing; comes back when the sheet closes; tap reloads; tap with typed text asks (also in a tab that is not shown, also read-only), with an `UnsavedWork` asks, a sheet opened during the question stops the reload; hidden while a payment is in flight; first build, resume and a closed sheet each check, and nothing after dispose; `Not now` keeps the page; x hides and writes the day; 320 wide at text scale 2.0 overflows nothing and no word breaks.
- `test/contracts/web_build_id_test.dart`: (`library;`, file-level `@Timeout`, Linux only: `sha256sum`) runs the marker part of the build script in a temp folder: same files = same id, a changed `lib` file = another, a changed doc = same; the script passes the define and writes the file after the build; the router gives every branch an observer.
- Mutations: compare with `==`; drop each hide condition; ignore other tabs; take the dismissed day in UTC; skip the ask; drop the payment condition; drop the second look after the question.
- By hand: local release build served from a folder, marker file edited, bar seen, refresh seen.

## Review 1 (2026-12-31)

Not converged. Folded: `canPop` instead of a count and after-frame notice; unsaved results ask instead of hide; payment; script pins; hash with paths; tests. Not taken: leaving the `version:` line out of the id (the bump changes `lib/` and what the app shows).

## Review 2 (2026-12-31)

Not converged: the payment sentence was wrong (the page holds the backup of a late webhook). Folded: hidden while a payment is in flight; the coach upload; read-only fields; check on tab activity; the limit counts answers; tests. Accepted: the card on Home, the page content moving by one line when the bar comes.

## Review 3 (2026-12-31, the changes of review 2 only)

Two P2, folded as suggested: the coach's dictation counts as unsaved work; the tap looks at every condition first. No open finding.

## Code review (2027-01-01)

No P0 or P1. Folded: a failed check rests a minute (offline, every sheet asked again); the tests build the real `MainShell`; `PushTap.typing` is not asked (Edit Profile is a page on its tab, and its count drops only after the last notice, so the bar would have stayed away); no latch in `TabActivity`. Left: a refresh does not wait for writes of the last instant, as any reload of the page; after a rollback of the site the bar offers the version that is live.
