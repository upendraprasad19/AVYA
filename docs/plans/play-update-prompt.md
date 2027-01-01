# Android: a bar that says an update is on Play (OI-668, second half)

Founder: 2026-12-09 once a day at most; 2027-01-01 ("Ok"): not Google's pop-up by itself at the start, but the quiet bar of the website; a tap on it opens Google's pop-up. The must-update screen (first half) is in main since PR 770.
Execution mode: inline, one worktree (`play-update-prompt`). Tier M (a new plugin in the Android build). No server, no table.

## What the user sees

`An update is ready.` `Update` `x` above the bottom tabs. `Update` opens Google's own window; the download runs while the app is used (Play shows its progress; the bar is away). Then `Update downloaded.` `Restart` `x`. The x hides the bar until the next day in India. Nothing opens by itself.

## What is there today

- `WebUpdateBar` (`lib/shared/widgets/web_update_bar.dart`): when it may stand there (`_mayShow`), what a restart would lose (`_wouldLose`), the question before it, the look. Its source is `WebUpdate` (`showable`, `check`, `dismiss`). `MainShell` draws it on every platform; off the web its source never has news.
- `in_app_update` 5.0.0 needs Flutter 3.44, we are on 3.41.4: 4.2.5, pinned. Read in its source (`InAppUpdatePlugin.kt`):
  - `checkForUpdate` adds its activity listeners again on every call, and makes a new manager. Without an activity it answers, then throws: Flutter catches that (`DartMessenger.invokeHandler`), so the app gets an error and does not end. Our manifest keeps the activity through rotation, language and font size.
  - Its Dart side throws `StateError` on a status it does not know.
  - `startFlexibleUpdate` answers when the download is finished, refused or failed; after the activity was made anew the refusal is lost and it never answers. A download cancelled from the notification has no error code: no answer either. Only this call registers the listener that feeds `installUpdateListener` (the one made at the start is never registered), and that stream must be listened to BEFORE it. So after a restart of the app there is no stream: it is a shortcut, `check()` is the truth.
  - `completeFlexibleUpdate` never answers, and needs a `checkForUpdate` in the same process first.
  - After a killed process `checkForUpdate` says `developerTriggeredUpdateInProgress` with the install status.

## Design

1. **`UpdateSource`** (abstract `ChangeNotifier`, `lib/core/services/update_source.dart`): `showable`, `text`, `action`, `restarts` (the action ends the running app), `check()`, `act()` (gives back a line for the user when it could do nothing), `dismiss()`. `WebUpdate` becomes one (`act` = reload the page), `PlayUpdate` the other.
2. **`WebUpdateBar` -> `UpdateBar`**: one bar over an `UpdateSource`, `UpdateSource.current` = web / Android / none. All conditions of `_mayShow` stay word for word and hold for every action, `Update` too (one bar, one rule). Only the question is for `restarts` alone: Google's window lies over the app and ends nothing. First commit: this move with no change of behaviour, the web tests green with only names changed; Android comes after it. `MainShell` keeps a const default (`const UpdateBar()`, source null = `UpdateSource.current`); tests pass their own source.
3. **`PlayUpdate`** (`lib/core/services/play_update.dart`) over `PlayUpdateApi` (the plugin; a fake in tests), Android only.
   - States: nothing / available / downloading / downloaded. `showable` = (available or downloaded, asked first: nothing else is read or woken without news) and `configBox['play_update_dismissed_on']` is not today. One day key for both texts: an x on `Restart` hides it until tomorrow too.
   - Mapping of a look, in this order: install status `downloaded` = downloaded, whatever else it says; `pending`, `downloading`, `installing` = downloading; `updateAvailable` and flexible allowed = available; else nothing.
   - The whole mechanism (`api` = the plugin, `_inFront` = lifecycle state resumed or not known yet):

```dart
Future<void> check() async {                       // first shell, resume, TabActivity
  if (!enabled || !_inFront()) return;
  if (_restUntil?.isAfter(clock()) ?? false) return;
  await _look();
}

Future<bool> _look() => _looking ??= _ask().whenComplete(() => _looking = null);

Future<bool> _ask() async {                        // true = Play answered
  var answered = false;
  try {
    _state = _map(await api.check().timeout(const Duration(seconds: 10)));
    answered = true;                               // a later answer goes nowhere
  } catch (e) { _reportOnce(e); }                  // also StateError: unknown status
  _settle(answered ? 6 h : 30 min);
  return answered;
}

void _settle(Duration rest) {                      // the ONLY place for rest + timer
  final downloading = _state == downloading;
  if (downloading) rest = 10 min;
  _restUntil = clock().add(rest);
  _timer?.cancel();
  _timer = downloading ? Timer(rest, () { if (_inFront()) unawaited(_look()); }) : null;
  notifyListeners();
}

Future<String?> act() async {                      // gives back a line, or null
  if (_acting) return null;                        // a second tap
  _acting = true;
  try {
    final wanted = _state;
    if (!await _look()) return PlayUpdateCopy.noAnswer;   // joins a look under way
    if (_state != wanted) return null;             // the bar already says the new truth
    if (wanted == downloaded) {
      unawaited(api.complete().catchError(_reportOnce));  // never answers
      _restUntil = null;                           // the next look tells if it failed
    } else if (wanted == available) {
      _events ??= api.events.listen(_onEvent, onError: _reportOnce);  // before start
      _state = downloading;
      _settle(10 min);
      unawaited(api.start().then(_onEvent, onError: (_) => _onEvent(failed)));
    }
    return null;
  } finally { _acting = false; }
}

void _onEvent(event) {                             // stream and answer, same rules
  if (event == downloaded) { _state = downloaded; return _settle(6 h); }
  if (_state != downloading) return;
  if (event == canceled) { _state = available; dismiss(); return _settle(6 h); }
  if (event == failed)   { _state = available; return _settle(6 h); }
}                                                  // every other event: nothing
```

   - Read off it: no look runs while `act` starts the window (it waited for the one there was), and none for 10 minutes after; `_acting` is set before the first await. A timer that fires in the background ends there; resume looks, `_settle` arms the next. A start whose answer was lost cannot disturb a later one: the plugin keeps one `updateResult`, and the second start replaces it. A look that was asked before, and answers after, a `downloaded` event costs 10 minutes at most.
   - The stream after the plugin made a new manager is not proven: the timer is there for that.
   - The line (`Google Play did not answer. Try again in a moment.`) is shown by `UpdateBar` with `ScaffoldMessenger.of(context)`. After `failed` the bar is back with `Update`: that is the retry.
   - Looks a day: about 4, plus 6 an hour while downloading. Each leaves one lifecycle listener in the plugin until the process ends, which for a flexible update does nothing but read Play's local answer at a resume.
   - `play_update_failed` with the step and the error code, each once per start, in `kErrorEvents`: silent for the user, a broken integration is seen. (An APK that is not from Play fails always: every tester today.)
   - From the last review, in the code: an older look never overwrites a `downloaded` event (a counter); the plugin's answers are mapped by hand to the same events as the stream; a `start` that throws at once counts as failed; a failed start is reported too; `busy` while a tap looks (the button is dim); `dispose`.
4. What a restart can lose: nothing that is stored. The same as when Android ends the app: an awaited `put` is in the file, unsent rows wait in Hive and go out with a later sync (`sync_service.dart:864`: a delay, never a loss). A Play purchase: while it runs the paywall is open, so the bar is away; once Google has taken the money RevenueCat's SDK has it or sends it at the next start, and its webhook tells our server (`isPaymentInFlight` is Razorpay's alone and stays for the web).
5. Names and lists that follow: `play_update_dismissed_on` in `_intentionallyShared` (`user_config_migrator.dart`), `PlayUpdateCopy` (`lib/core/copy/play_update_copy.dart`), the glossary, rule file `play-update.md` and the index, `web-update.md` and `web_build_id_test.dart:82` with the new bar name, a registry entry if the gate asks.
6. Under the must-update screen the bar is covered and takes no touch; nothing else joins the two.
7. The plugin adds no permission and sends no data of ours: no change in the Data safety answers.

## Not in this change

Google's full-screen update. iOS. An automatic pop-up.

## Tests

- `play_update_test.dart`, over a fake whose every answer is a `Completer` the test holds and whose stream the test feeds (an instant fake proves none of the races): every row and the ORDER of the mapping; the three rests; the timer only while downloading; a check while a tap looks, and a tap while a check looks; not in the background, not on web or iOS; a tap opens one window; a stale answer opens none; refused, cancelled on the stream, failed both ways, never answered, each too late; `downloaded` in every state and twice; listened before the start; after a restart of the app; Restart when Play says something else; an unknown status; the x on each text and the next day; the event once per start.
- `update_bar_test.dart`: today's tests of the web bar with only the name changed; `Update` asks nothing though text is typed; `Restart` asks; away while downloading; 320 wide at text 2.0.
- `web_build_id_test.dart` and the rule files follow the new names; a contract test pins `in_app_update: 4.2.5` exactly, as `purchases_package_dormant_test.dart` does.
- Mutations: each mapping row, each rest, the question for `Update`, no question for `Restart`, two windows, waiting for `completeFlexibleUpdate`, starting without the fresh look, each condition of `_mayShow` after the move, the joined look, the second tap, the state read again after the look, the timer armed again and cancelled, `only while downloading`, the `canceled` branch, `onError`, the platform gate, the order of the mapping, the stream opened too late, the event per check.
- CI builds the app with the plugin (debug). R8: the release build of `/build-apk` (the next one the founder asks for) is opened and `play_update_failed` must carry Play's own error, not a missing class.
- On a phone, founder: 1. build A in the internal track, installed FROM Play; 2. build B uploaded there; 3. open the app, the bar shows. An APK that was sent never shows it: `play_update_failed` in `client_errors` tells that case from a fault.
