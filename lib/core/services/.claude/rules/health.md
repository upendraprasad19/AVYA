---
paths:
  - "health_read_service.dart"
  - "health_write_service.dart"
  - "health_sync_service.dart"
  - "imported_weigh_in.dart"
  - "steps_reread.dart"
  - "sleep_nights.dart"
  - "water_target_service.dart"
  - "measurement_flags.dart"
  - "body_fat_default_healer.dart"
  - "sync/measurement_push_rules.dart"
  - "sync/sync_health.dart"
  - "sync_domains/health_sync_domain.dart"
  - "sync_service.dart"
  - "sync_flags.dart"
  - "day_rollover_service.dart"
---

# Steps, sleep, water and body measurements

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `health_write_service` | `health_write_service.dart` (water / weight / sleep / readiness / urine / hydration / measurement; `logMeasurement` normalises the part, rounds to 0.1 cm and rejects an unregistered part or a value outside `kBodyMeasurementSpecs` (L2b Landing A, OI-297); `logMeasurements` (Landing B) is the sheet's batch writer: validate the whole map first (rounded, all-or-nothing, one `measurement_value_rejected` event per call), then ONE put and one fan-out under the same `<date>::measurement` lock; the record shape is `measurementRecordWith`; `measurement_flags.dart` holds the flag `enable_body_measurements`, default ON since 2026-10-16 (a stored `false` is the kill switch), platform tier by an exact-path rule) | `health_read_service.dart` (`measurementHistory` / `latestBySite` for the coach and, since Landing B, `bodyMeasurementsProvider` for the sheet and the prompt; Landing C adds the pure `firstBySiteOf`, the OLDEST value per site, for the Progress comparison card) |
| `daily_steps` (AS2d2, OI-724, `5d2a7e`) | today: `health_sync_service.dart` `_syncToHiveLocked`, IST midnight to now, stored only when it is more than the row holds (a new install counts from its own start, `c96907`); the restore (`sync/sync_health.dart` `_restoreStepsLogs`) raises a smaller local count too, as the sync can run first; past days: `steps_reread.dart` `StepsReread.run`, once an IST day over the last 14 days, through `health_write_service.dart` `raisePastSteps` (never lowered, 0 never stored, owner checked after every wait). One caller, NOT awaited: the splash waits for that sync. The marker `steps_reread_on` is written only when all 14 days were answered, and a 0 answer does not answer a day whose row holds steps (a restore onto a new phone, diagnose `3c8e1f`). | `today_steps.dart`, `ai_snapshot_builder.dart` `_getStepHistory`; `health_read_service.dart` `stepsByDay` / `stepsCheckedOn` -> the Captain's Log's usual steps (AS2d4), which counts only days up to the marker |
| `weight_logs` from the phone (OI-713, `4d9b27`) | `imported_weigh_in.dart` `ImportedWeighIns`: the last reading of six days (`kWeighInWindowDays - 1`: an older one stands outside the mean the targets follow) goes under the day it was MEASURED on, never under today again and again; a day that has a weigh-in keeps it, only an earlier reading of the same day gives way; the newest weigh-in goes into the profile through `writeWeighInToProfile`, which the app's own weigh-in uses too (Edit Profile writes the typed weight with the rest of its form, after the weigh-in). Row and profile go together: when the profile cannot be written the new row is taken back, else the next start would find the day done. The sync runs before the restore, so a reading WAITS in memory until `ownLogsBackForCurrentUser` (a profile on the phone does not say that the weigh-ins came back, or that it is not weeks old); one that never gets its turn is read again at the next start. `ImportedWeighIns.onStored` (set in `lib/app.dart`) reads the screens again and says moved targets with their numbers. | as every `weight_<IST day>` row |
| `sleep_logs` from the phone (AS2d3, OI-695, `7b3e90`) | `sleep_nights.dart` `syncSleepNights`, the only caller of `health_write_service.dart` `keepFullerSleep`: a sleep belongs WHOLE to the day its middle falls in (18:00 to 18:00, the phone's clock); only a shorter `health_connect` row is replaced, yesterday's too; a missing yesterday is not filled (the sync runs before the restore). By hand and coach: `logSleep`. | ONE row rule in `health_read_service.dart` (`sleepHoursForDate`, `sleepHoursByDay`; a restored row has only `duration_hrs`, OI-726): never read the hours of a row yourself. `sync_health.dart` `_syncSleepLogs` |
| `water_target` | `water_target_service.dart` (the numbers of a rest day and the own target; the day's 500 ml and the ceiling are `nutrition/services/water_day.dart`, what the steps add is `waterStepsMl`; `setUserOverride` clamps to 2000..5000; its only UI door is Home's EDIT TARGET sheet, `_EditWaterTargetSheet` in `lib/features/home/widgets/water_quick_sheet.dart`, typed through `WardNumberInput`: typing is never rewritten, SAVE is disabled while the field is empty or outside the user's minimum (2500 men, 2000 women) to 5000 and the range line warns, the steppers start from the typed value; diagnose `3f8d1c`, test `test/contracts/water_target_typing_test.dart`) | `waterTargetProvider` |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| An upsert body carries NULL for a column the device does not hold | A Map upsert body's null blanks another device's value; an absent key is left alone. `_syncMeasurements` sends `measurementMergeSafeBody`, fingerprints the legacy `measurementFingerprintContent` (a body change or the `disable_measurement_merge_safe_push` toggle: no re-push; a registry token: one). `c8a4d1`, class 2.100, siblings OI-332. | `body_measurement_push_merge_safe_test.dart` |
