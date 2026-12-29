# First month, piece 2b: a tap on a message opens its screen

Branch `fm-tap-opens`, PR into `develop`. Agreed by the founder 2026-12-28 (brief, piece 2, point 5).

## Today

Every push carries `data: {screen: ...}` (`supabase/functions/_shared/send_notification.ts`). The app's click
listener (`notification_inbox_service.dart` `init`) only files the message in the inbox, so a tap opens
whatever was open last. The server's name for the coach is `/ai_coach`, the app's path is `/ai-coach`.

## The rule

`lib/core/router/push_tap.dart`:

- `kPushScreens`: the server's screen names and where each one is. An unknown name does nothing. A test
  reads every screen the Edge Functions send and finds each in the map, and every target in the router.
- `PushTap.tapped(screen)` keeps the last tapped screen in memory. It is taken once, by the shell with the
  five tabs, which exists only after sign-in, restore and onboarding. So a cold start, a signed-out start and
  a tap while the app is open are one path. After ten minutes it is forgotten.
- `PushTapOpener` wraps the shell. `/train` switches to the Workout tab as it was left, so a running workout
  is never closed. Every other screen is opened by its path. With Edit Profile open, a message for Profile
  opens nothing: the typed changes would be lost.
- A dialog or sheet that is open over the whole app stays; the screen is behind it when it closes.

The click listener passes the screen on before it files the message, so a failure to file cannot stop it.
Web has no pushes. No server change, no stored data.

## Tests

Widget tests on a shell with five tabs: warm tap, tap before the shell exists, tap that waits for sign-in, unknown and
missing names, taken once, forgotten after ten minutes, the running workout kept (from another tab and from
Workout itself), Edit Profile kept, each target. The two source checks above. Breaks of each rule.

## Not covered by a test

The OneSignal plugin's own delivery of a click after a cold start: a phone check after the founder's build.
