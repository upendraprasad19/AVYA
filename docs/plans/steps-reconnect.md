# Health Sync: back after a new install, read when you come back, and a sheet that explains itself (OI-776)

Branch `steps-reconnect` · tier M (`health_sync_service.dart` is `account`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-step-sync-off-after-reinstall-c96907.md` · drawing agreed with the founder on 2026-12-27

## 1. What is wrong, for a person

You install the app again, or on a new phone, and sign in. Your steps are gone from Home from then on: it says "0/10k", every day. Nothing tells you that the sync is off. Its switch is kept on the phone and starts off, and Android takes the permission back with the app. If you find the sheet, it shows a word and a button and not what is read or why, and when the phone refuses nothing happens at all. And with the sync on, the app reads the phone only when it starts anew: come back to it in the evening and Home shows the count of the morning.

## 2. The change

1. **Home's STEPS row says what is so** (`stepsTileNote`): CONNECT while the sync is off, APP ONLY in a browser, the number otherwise. Steps typed by hand still show.
2. **The sheet comes up by itself, once** (`HealthReconnectSlot`, `healthSyncLapsed`): for an account with a step count from a phone's health store in the last 30 days, on a phone whose switch nobody touched. It waits for the restore that brings those rows, and while anything lies over Home. One tap and Android's own window: the permission cannot be taken for granted, Android asks the user. A user who closes it finds CONNECT on Home.
3. **The phone is read again** when the user comes back to the app and when the sheet opens (`readAgain`): at most once a minute, only with the sync on, and never with the system's window.
4. **The sheet** (`BiometricSyncCard`): what is read and why, one button; when connected the three values with the time they were read, and SYNCED as the way out, which asks once. Refused: what to do in the phone's settings. No Health Connect: where to get it.

## 3. What a user sees

- **Day 1, new user:** Home's row says CONNECT; the sheet does not come by itself (no earlier counts). Free, as before.
- **New install, week 1:** the sheet comes once after the sign-in, "Get your steps back".
- **Later:** nothing new, but the count on Home is that of the last minute.

## 4. Not done

- **Reading while the app is closed.** The phone counts anyway, and the app fetches the last 14 days on the first start of a day. It would need one more permission (told to the founder on 2026-12-27).
- **The days between two installs.** While no app holds the permission, Android does not count them.
- **Workouts, resting heart rate and body fat from Health Connect.** After the Android build, each with a feature that uses it: Google Play allows no data type without one.
- **An iPhone** has its own health store and no "missing" state; the texts name Health Connect because the Android app is what is built first.

## 5. Risks

| Risk | Answer |
|---|---|
| The system's window opens without a tap | `syncToHive(mayAsk: false)`; a test counts the plugin's calls |
| A loop: the window closes, the app "comes back", asks again | the read never asks; the switch is stored only after a yes |
| The sheet lies over something, or comes twice | it waits for Home to be on top; the mark is stored before it opens |
| Another account on the phone | the mark holds the account |
| The start of the app and a return to it read at once | the in-flight guard of `syncToHive` (OI-45) |

No kill switch: the old path is the start of the app, which stays as it is; the rest is a sheet and a word.

## 6. Proof

The tests of the diagnosis and its breaks; a picture of every state in the app's fonts, looked at. On the phone (Phone Check page): install anew, sign in, the sheet comes, connect, steps on Home; walk, come back to the app, the number has moved; SYNCED asks.
