---
paths:
  - "models/app_notification.dart"
  - "providers/notifications_inbox_provider.dart"
  - "providers/profile_provider.dart"
  - "providers/wake_up_time_provider.dart"
  - "screens/notification_settings_screen.dart"
  - "screens/notifications_screen.dart"
  - "screens/profile/health_sync_subtitle.dart"
  - "screens/profile/profile_content.dart"
  - "screens/profile/screen.dart"
  - "services/health_sync_lapsed.dart"
  - "services/morning_message_hours.dart"
  - "services/notification_inbox_service.dart"
  - "services/notification_prefs_repository.dart"
  - "services/workout_reminder_reach.dart"
  - "widgets/biometric_sync_card.dart"
  - "widgets/health_sync_sheet.dart"
---

# Health sync, notifications and their preferences

## What lives here

- `widgets/health_sync_sheet.dart` — `showHealthSyncSheet(context)`: the bottom sheet with the full `BiometricSyncCard` (toggle, sleep log, live steps and sleep). Two doors: Profile's "Health Sync" row and Home's STEPS tile (2026-12-09; it was a private `part` extension of `ProfileScreen`). It takes a context only and reaches providers through `ProviderScope.containerOf` captured before any await, because its callbacks outlive the screen that opened it. SoT `biometric_sync_state`; pin `test/contracts/biometric_sync_state_test.dart` (watch, not snapshot; `toggleSync` awaited), `test/widgets/health_sync_sheet_open_test.dart`. The Log Sleep sheet (`ManualSleepSheet`, public for tests) uses `WardNumberInput` 2.1: Save is disabled unless `manualSleepHoursOf` reads 0 < h <= 24, and the `0 to 24 hours` line warns while a typed value is invalid (diagnose 8b2e6d, `test/contracts/nutrition_number_fields_test.dart`).
- **The sync after a new install (OI-776, `c96907`):** `health_sync_enabled` is a switch of the phone (configBox; null = nobody touched it since the sign-in, a sign-out clears it) and Android takes the permission back with the app. `healthSyncLapsed` (`services/health_sync_lapsed.dart`): a `health_connect` step row in the last 30 days, a null switch, and no off by this account on this phone. `HealthReconnectSlot` then, once Home is in front with nothing over it: where THIS account turned it on here and the phone still allows it, `resumeSync` turns it on without a word (the permission is the app's, not the account's; an iPhone never says what it allows, so there it is the sheet); else the sheet, once for an account until a new on (`takeReconnectAsk`). `health_sync_choice:<uid>` (true / false) and `health_reconnect_asked:<uid>` live in `migrationBox`, which a sign-out leaves alone; `BiometricNotifier` is their one reader and writer. **Only `toggleSync` opens the system's window** (`requestPermissions`); `syncToHive` never asks, at a start of the app neither. It asks the phone each time what it allows, steps and weight one by one (a user may allow one of them); a no turns the switch off (Home: CONNECT), no answer leaves it. A return to the app and an opened sheet call `readAgain`: once a minute at most, only while on. Every question to the phone ends after 10 seconds (the past days: 5 each). `toggleSync` returns a `HealthToggle`; a refusal writes nothing. SYNCED asks before it turns off. Tests: `test/widgets/health_reconnect_slot_test.dart`, `biometric_sync_card_test.dart`, `test/contracts/health_sync_read_again_test.dart`, `test/profile/biometric_provider_behavioral_test.dart`.
- `notifications_screen.dart` + `notification_settings_screen.dart` — inbox via `NotificationInboxService`.
- **A reminder is promised only through `workoutReminderReaching`** (first month 2c, `services/workout_reminder_reach.dart`, SoT `workout_reminder_reach`): the database rule `workout_reminder_open` pinned by a fixture, after the phone's and the person's own switches. The usual workout time has ONE picker, `pickWorkoutTime` (quarter hours, 4:00 AM to 10:45 PM); a stored time off the quarter stays until another is picked.
- **A tap on a push opens the screen it names** (first month 2b, `lib/core/router/push_tap.dart`, SoT `push_tap_screen`): `kPushScreens` maps the server's `data.screen` (its `/ai_coach` is our `/ai-coach`) to our path; `PushTap` holds the tapped screen until `PushTapOpener`, round the five tabs, takes it (so it waits for sign-in and restore). `/train` opens as it was left; while Edit Profile is open anywhere (it counts itself in `PushTap.typing`; a new form with typed text does the same) every tap is only a touch on the tab: a running workout and typed changes are never lost. A new screen name goes into the server type `PushScreen` and the map in the same change; an older app ignores a name it does not know. Pin `test/router/push_tap_opens_screen_test.dart`.
- **It lands on the thing** (push-lands, `d4b7e9`): `data.spot` (`kPushSpots`) is a place on that screen; the weight sheet is opened by `PushTapOpener` itself, never by a listener on Home. The shared sender adds `chat_for` to every push for the coach, so its words stand in the chat. A new push names the exact place, not only the screen. Test `test/router/push_tap_lands_test.dart`.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `notification_preferences` | `NotificationPrefsRepository.write` → Hive `userBox`, then `_syncUserPreferences` → the `merge_notification_preferences` RPC (per-key additive). ⚠ NOT a plain upsert of the jsonb column — see `lib/core/services/CLAUDE.md`. | `NotificationPrefsRepository.read` locally; server-side the ten push jobs via `_shared/notification_prefs.ts`, which reads `user_preferences.notification_preferences` first and only falls back to the legacy `snapshot_json` key for users the column does not answer for (that fallback retires with APK +39 — **OI-141**). Restored by `_restoreUserPreferences` → `adoptFromCloud`, per-key LOCAL-wins. OI-98 / `e4a1b7`. Of each key only `enabled` counts, and only a literal `false` is off; a stored `time` or `day` has no reader (OI-737, `a3e7d5`). The one time on the screen is the profile's `wake_up_time` (`wakeUpTimeProvider`), which the morning message goes by; its hours are `morning_message_hours.dart`, held to the two crons by a test. Eleven keys since the weight photo timeline slice 4: `weekly_checkin_reminder` (settings row "Monday Weigh-in & Photo" directly under Morning Check-in, free and PRO, ON until turned off) is read by `morning-alert` for the Monday weigh-in and photo sentence; pin `test/profile/notification_settings_weekly_checkin_row_test.dart`. |
