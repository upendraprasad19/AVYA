# First month, piece 2b: a tap on a message opens its screen

Branch `fm-tap-opens`, PR into `develop`. Agreed by the founder 2026-12-28 (brief, piece 2, point 5).

## Today

Every push carries `data: {screen: ...}` (`supabase/functions/_shared/send_notification.ts`). The app's click
listener (`notification_inbox_service.dart` `init`) only files the message in the inbox, so a tap opens
whatever was open last. The server's name for the coach is `/ai_coach`, the app's path is `/ai-coach`.

## The rule

`lib/core/router/push_tap.dart`:

- `kPushScreens`: the server's screen names and where each one is. An unknown name does nothing. The
  server's names are a type (`PushScreen` in `send_notification.ts`), so a sender with another name does not
  compile; a test holds the type equal to the map, and finds every target in the router.
- `PushTap.tapped(screen)` keeps the last tapped screen in memory. It is taken once, by the shell with the
  five tabs, which exists only after sign-in, the restore screen and onboarding (a returning
  user reaches it while the rest of the restore still runs, as Home always did). So a cold start, a signed-out start and
  a tap while the app is open are one path. After ten minutes it is forgotten.
- `PushTapOpener` wraps the shell. `/train` switches to the Workout tab as it was left, so a running workout
  is never closed. Every other screen is opened by its path. While Edit Profile is open, in front or behind
  another tab and however it was opened, a tap is only a touch on the screen's tab: opening by path would
  close the form and lose what was typed. The form counts itself (`PushTap.typing`), because the router's
  address does not show a form that was pushed.
- A dialog or sheet that is open over the whole app stays; the screen is behind it when it closes.

The click listener passes the screen on before it files the message, so a failure to file cannot stop it.
Web has no pushes. Two functions call OneSignal themselves and name no screen (`promote-community-item`,
`proactive-coach-promotion`): a tap on those opens the app as it was, as today.

On the server only a type changes, so nothing is deployed for this. No stored data.

Accepted: a tap made while signed out opens its screen for whoever signs in within ten minutes. It is a tab
of that person's own.

## Tests

Widget tests on a shell with five tabs: warm tap, tap before the shell exists, tap that waits for sign-in, unknown and
missing names, taken once, forgotten after ten minutes, the running workout kept (from another tab and from
Workout itself), Edit Profile kept (opened by path, pushed over Home, pushed over a Profile screen), each target. The two source checks above. Breaks of each rule.

## Not covered by a test

The OneSignal plugin's own delivery of a click after a cold start: a phone check after the founder's build.
