# Health Sync: back after a new install, read when you come back, and a sheet that explains itself (OI-776)

Branch `steps-reconnect` · tier M (`health_sync_service.dart` is `account`) · execution mode: inline · diagnose `docs/diagnoses/2026-12-27-step-sync-off-after-reinstall-c96907.md` · drawing agreed with the founder on 2026-12-27

## 1. What is wrong, for a person

You install the app again, or on a new phone, and sign in. Your steps are gone from Home from then on: it says "0/10k", every day. Nothing tells you that the sync is off. Its switch is kept on the phone and starts off, and Android takes the permission back with the app. If you find the sheet, it shows a word and a button and not what is read or why, and when the phone refuses nothing happens at all. And with the sync on, the app reads the phone only when it starts anew: come back to it in the evening and Home shows the count of the morning.

## 2. The change

1. **Home's STEPS row says what is so** (`stepsTileNote`): CONNECT while the sync is off, APP ONLY in a browser, the number otherwise.
2. **The sync comes back by itself where the phone still allows it** (`resumeSync`): a sign-out clears the switch and not the permission. Without a word and without a window. Not for an account whose user turned it off on this phone.
3. **Else the sheet comes up by itself, once** (`HealthReconnectSlot`, `healthSyncLapsed`): for an account with a step count from a phone's health store in the last 30 days. It waits for the restore that brings those rows, and until Home is in front with nothing over it. A tap on Connect opens Android's window for steps and weight, then the one for sleep: the permission cannot be taken for granted, Android asks the user. A user who closes the sheet finds CONNECT on Home.
4. **The phone is read again** when the user comes back to the app and when the sheet opens (`readAgain`): at most once a minute, only with the sync on.
5. **Only a tap opens the system's window.** `syncToHive` never asks, at a start of the app neither (it did when a permission was missing: whoever allowed the steps and not the weight met the window at every start). Steps and weight are asked for one by one. When the phone allows neither any more, the switch goes off and Home says CONNECT.
6. **The day's count only grows.** On the day of a new install the phone counts from the new permission on; the row from the cloud knows more.
7. **The sheet** (`BiometricSyncCard`): what is read and why, one button; when connected the three values, the time THIS phone was read, the day of an older weight, and SYNCED as the way out, which asks once. Refused: what to do in the phone's settings. No Health Connect: where to get it.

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
| The system's window opens without a tap | `requestPermissions` has one caller, `toggleSync`; a test counts the plugin's calls |
| A loop: the window closes, the app "comes back", asks again | the read never asks; the switch is stored only after a yes |
| The sheet lies over something, or comes twice | it waits for Home to be on top; the mark is stored before it opens |
| Another account on the phone | both marks hold the account; the owner is asked again after the wait |
| An answer of the phone that never comes | each ends after 10 seconds, and the next read works |
| The user turned it off, signs out and in | the off is kept outside the box a sign-out clears |
| The start of the app and a return to it read at once | the in-flight guard of `syncToHive` (OI-45) |

No kill switch: the old path is the start of the app, which stays as it is; the rest is a sheet and a word.

## 6. Proof

The tests of the diagnosis and its breaks; a picture of every state in the app's fonts, looked at. On the phone (Phone Check page): install anew, sign in, the sheet comes, connect, steps on Home; walk, come back to the app, the number has moved; SYNCED asks.
