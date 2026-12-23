# The notification rows tell the truth (OI-737)

Date: 2026-12-24 (v3, after three independent reviews; v1 also held the reminder card R1 and both its seats asked for a split). OI-737 only. The port of the reminder rule, the workout time in the row and the R1 card are the next unit, behind a switch, after the server's flip. Execution: inline, one worktree. Tier `account` (a profile write). No migration, no Edge Function, no sync file.

**One sentence.** Each notification row says when its message comes, in words that are true before and after the server starts sending the workout reminder early, and the one time a user can set there is the one the server reads.

## What is wrong (writers and readers, read at `6124e9825`)
- `lib/features/profile/screens/notification_settings_screen.dart` writes `notification_preferences.{morning_checkin,workout_reminders}.time` and `.weekly_recap.day` (`_setTime`, `_setDay`); the only readers are the same screen's `_getTime` and `_getDay`. The server reads `enabled` alone (`_shared/notification_prefs.ts`).
- The morning message goes out at the quarter hour at or before `user_profile.wake_up_time` (07:00 without one), by two crons (migration 046) whose runs, 03:30 to 12:15 IST, reach a wake-up time from 03:30 to 12:29. The workout reminder goes to whoever has a planned, unlogged day, at 21:00 today and, after AS7's flip, before the usual training time. The recap goes out on Sunday evening to PRO users who were active in the last 14 days.
- `profile/screen.dart:286-291` gives 07:00, 18:30 and Sunday as defaults nobody chose.
- `_getEnabled` reads a map without `enabled` as OFF (`== true`), the server and `NotificationPrefsRepository.normalize` as ON; its own comment says `!= false`. `_setTime` on a row nobody toggled wrote exactly such a map: the row then showed OFF, and the message came.
So a user picks a time or a day and nothing changes, and a row can show OFF while the message is on.

## D1. The rows (for everyone, no switch)
One dim line under the title, on a line of its own, the time chip at its end; there only while the row is on:
- **Morning Check-in**: `Around your wake-up time`, with the time chip. The chip shows the profile's `wake_up_time` as `HH:MM` (07:00 without one); the list is 05:00 to 09:00 by the half hour plus the stored time. Outside those hours the line is `No message for this wake-up time. It comes for one from 3:30 AM to 12:29 PM.`
- **Workout Reminder**: `On training days, when your workout is not finished yet` (a day the coach logged in part gets the reminder too). No time picker: today no time moves it, and after the flip it is the usual training time of Edit Profile.
- **Weekly Recap**: `Sunday evening, with PRO`. No day picker; `_DayPicker` goes.
- `_getEnabled` becomes `!= false`.
The defaults lose `time` and `day`. A stored `time` or `day` stays where it is and nothing reads it: no migration of a value that did nothing.

## D2. The wake-up time: read and written
- **Read**: `wakeUpTimeProvider` (autoDispose, `lib/features/profile/providers/wake_up_time_provider.dart`): the auth token, `restoreCompletedTickProvider` (a restore writes the box and rebuilds no profile provider) and the `wake_up_time` of `userProfileProvider`; the value comes from `UserRepository`; none unless the open boxes belong to the signed-in user. `clockOf(Object?)` (pure, `lib/core/utils/clock_text.dart`): `HH:MM` from `HH:MM` or `HH:MM:SS`, 00 to 23 hours and 00 to 59 minutes, spaces around it allowed; anything else is none. After a restore the box holds `07:00:00`.
- **Write**: `userProfileProvider.notifier.updateProfileIf` with `{'wake_up_time': 'HH:MM:00'}` (the shape Edit Profile writes) and `stillOwner` = the owner when the menu was opened (without one nothing is written). The time that is stored already writes nothing. It is the one profile writer: Hive first, the sync behind it, so Edit Profile, the coach and the server see one value. When it throws (the box refused), one line says that it was not saved and the chip shows what is stored; a push that fails is queued as ever.
- The screen stays a `StatefulWidget`; the chip is a small `ConsumerWidget` in the row's place for a control, so the row itself knows nothing of providers.
- The hours come from the crons: `morningMessageReaches(minute)` in `clock_text.dart`'s neighbour `morning_message_hours.dart`, 210 to 749 minutes; a test reads the two schedules out of the last migration that sets them and compares.
What else moves with the wake-up time: the coach's `typical_wake_time`, and with AS7 on whether the early reminder is too close to the morning message. Both want the true value.

## Files, pins, docs
Plan-review record `docs/plan-reviews/oi737-notification-rows.md`; the code review before the merge is self-initiated (tier `account`).
Changed: `notification_settings_screen.dart`, `profile/screens/profile/screen.dart`. New: the three small files above and the diagnose doc `docs/diagnoses/2026-12-24-notification-times-do-nothing-<id>.md` (tier account, template full: the class is "a writer without a reader").
Pins: `notification_settings_weekly_checkin_row_test.dart` (its harness gets a `ProviderScope`), `signed_out_provider_rebuild_behavioral_test.dart` (a row for the provider), `purchase_literal_inventory_test.dart` (the screen's count stays 1), `gate_coverage_test.dart`, `paywall_feature_label_test.dart`.
Docs: sot_registry (the `notification_preferences` concept: the screen's lines and that `time` and `day` have no reader; the wake-up time: a second writer beside Edit Profile, and the column is `time`), `profile/CLAUDE.md` (the `notification_preferences` row), functionality flow, naming (`clock text`), `blast_radius.yaml`, OI-737 closed in the same commit, `ship_dark_pending_review.yaml` (AS7's flip: OI-737 done; the row of the workout time follows with R1).

## Tests (each mutated once)
- Real Hive, the real screen: the stored wake-up time in the chip in each stored shape (none, `07:00`, `07:00:00`, `07:29`, garbage); a pick, and what the profile, the push map and Edit Profile's initial value then hold; an old `notification_preferences.morning_checkin.time` of another value kept in the box and not shown; a write that throws; an account switch while the menu is open; a restore tick while the screen is open; 03:29, 03:30, 12:29, 12:30.
- Both ways into the screen (Profile with `extra`, Settings without).
- `{time: '20:00'}` without `enabled`: the row is on; the next toggle stores `enabled: false` beside it.
- No control but the toggle on the workout and the recap row; the lines are gone when a row is off; at twice the text size on 320 points nothing overflows.
- The cron pin, red when a schedule changes.

## What a user sees
From the next app version on: true words in Notifications, one time that works. Free and PRO alike.

## Review log
**Seats A and B (on v1, with R1): changes needed**; both asked for a split. This plan keeps the rows alone; the port of the reminder rule and the card are the next unit.
**Seat C (fresh, on v2): changes needed**, 0 P0, 0 P1, 1 P2, 6 P3. Taken: the signed-out guard of the provider, "not finished" for "not logged", the hours as 3:30 AM to 12:29 PM, the range of a clock, the right row of the docs, the record and the code review named. Not taken: a morning chip that only shows the time and sends the user to Edit Profile (F7). The founder's complaint about this screen would be true again: a time that looks like a setting and is none.
