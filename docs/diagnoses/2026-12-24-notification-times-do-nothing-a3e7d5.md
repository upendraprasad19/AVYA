---
bug_id: a3e7d5
date: 2026-12-24
batch: OI-737
status: fixed
blast_radius: account
related_bugs: [a7e3d1, d4e8b2]
recurrence: "Third fault of this settings screen and its map: d4e8b2 (the map never reached the server), a7e3d1 (the count of what is on). The class is a control whose value has no reader."
symptom: |
  A user picks a time or a day under Notifications and nothing changes: the morning message goes by the wake-up time of the profile, the workout reminder comes at 21:00, the recap on Sunday evening. And a row could show OFF while the server still sent its message.
concept: notification_preferences
sot_registry_entry: notification_preferences
writers:
  - { file: lib/features/profile/screens/notification_settings_screen.dart, method_or_widget: "_setTime and _setDay wrote notification_preferences.<key>.time and .day; for a row nobody had toggled that map held no `enabled`", line: 120 }
  - { file: lib/features/profile/screens/profile/screen.dart, method_or_widget: "_loadNotificationPreferences gave 07:00, 18:30 and sunday as defaults nobody chose", line: 285 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "the save map: wake_up_time HH:MM:00, the one time the server reads", line: 2159 }
readers:
  - { file: lib/features/profile/screens/notification_settings_screen.dart, method_or_widget: "_getTime and _getDay, the ONLY readers of time and day", line: 99 }
  - { file: lib/features/profile/screens/notification_settings_screen.dart, method_or_widget: "_getEnabled read `== true`", line: 89 }
  - { file: supabase/functions/_shared/notification_prefs.ts, method_or_widget: "isNotificationEnabled: `=== false` alone", line: 258 }
  - { file: supabase/migrations/046_morning_alert_personalized_delivery_cron.sql, method_or_widget: "morning_alert_pick_quarter: wake_up_time", line: 16 }
hive_key_prefix: "notification_preferences"
hive_key_formula: "userBox['notification_preferences'][<key>]; userBox['profile']['wake_up_time']"
sync_methods: [syncProfileNow, _syncUserPreferences]
restore_methods: [restoreUserProfile, _restoreUserPreferences]
cloud_table: user_profile
cloud_columns: [wake_up_time]
contract_test_path: test/contracts/notification_rows_writer_to_reader_test.dart
ist_handling:
  - { file: lib/features/profile/services/morning_message_hours.dart, line: 8, fn: "kMorningMessageFrom, kMorningMessageTo: the two UTC crons as IST minutes" }
provider_invalidations: [userProfileProvider, wakeUpTimeProvider]
telemetry_op_types:
  success: []
  failure: [profile_write_service_patch_profile_with]
cross_account_guard: "The Hive owner is taken when the menu opens and checked inside the profile write lock (updateProfileIf, stillOwner)."
forbidden_patterns_checked:
  - { pattern: "'time' or 'day' written into notification_preferences", absent: true, scope: "lib/" }
  - { pattern: "pref['enabled'] == true", absent: true, scope: "lib/features/profile/screens/notification_settings_screen.dart" }
proposed_fix: |
  A row says when its message comes, in words that hold before and after the server sends the workout reminder early (AS7). The morning row shows and sets the wake-up time of the profile, through the profile writer Edit Profile uses; outside the hours of the two crons it says that no message comes. The workout and the recap row have no picker: no value moves them today, and after AS7 it is the usual training time of Edit Profile. `_getEnabled` reads as the server does (`!= false`). A stored time or day stays where it is and nothing reads it.
regression_test_planned: |
  test/contracts/notification_rows_writer_to_reader_test.dart (real Hive, the real screen: each stored shape in the chip, a pick, a pick of the same time, a restore while it is open, the four edges of the hours, a write that fails, another account in between, the rows without a picker, a map without `enabled`, twice the text size at 320), test/contracts/morning_message_hours_test.dart (the hours against the two crons), test/core/clock_text_test.dart, a case in test/contracts/signed_out_provider_rebuild_behavioral_test.dart.
mutation_proof: |
  18 mutants in a copy, one at a time, each confirmed in the file: `!= false` back to `== true`; a pick equal to the stored time written again; the time without seconds; the owner check of the write gone; the message of a failed write gone; the menu without the stored time; the hours always reached; the chip of a row that is off; the recap line gone; the provider without the restore tick, without the profile; both edges of the hours and one of the two crons; the hour range and the seconds of `clockOf`. 16 reddened at least one test. Two survived: each half of the provider's old guard (signed out, no box open) covered the other. It is one comparison now (the open boxes belong to the signed-in user), with a test of its own: never true reddens 5 tests, "no box open" alone reddens 1.
impact_analysis: |
  Everyone, free and PRO, from the next app version. The wake-up time also goes to the coach (typical_wake_time) and, with AS7 on, decides whether the early reminder is too close to the morning message: both want the true one. No migration, no Edge Function, no sync file.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "notification_settings_screen.dart, wake_up_time_provider.dart, clock_text.dart, morning_message_hours.dart; tests above." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "A pick writes userBox profile wake_up_time (HH:MM:00, the shape Edit Profile writes); the old time and day keys are kept, unread." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "user_profile.wake_up_time is `time` (001_create_users.sql:56); HH:MM:00 is what Edit Profile sends today." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Nothing rewritten." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "None." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "None changed." }
  - { tier: 7, name: "Cron jobs", status: verified, evidence: "morning_alert_deliver_late and _early as the last migration that sets them (046) has them; read by the test." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The pick goes with the profile push (sync_profile.dart), which morning_alert_pick_quarter reads." }
---

# The times under Notifications did nothing

Three controls wrote a value that only the same screen read back. The one time the server goes by, the wake-up time, was in Edit Profile alone.
