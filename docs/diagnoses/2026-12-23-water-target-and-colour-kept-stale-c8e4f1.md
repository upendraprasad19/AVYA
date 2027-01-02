---
bug_id: c8e4f1
date: 2026-12-23
batch: as4b1-daily-water
status: fixed
blast_radius: feature
symptom: >
  Five defects around the daily water target, found while planning AS4b-1 and by
  its two review rounds (not reported by a user). (1) After a weigh-in, an Edit
  Profile save or a restore, Home, the water sheet, the hydration card, the
  Nutrition ring and Nutrition History kept the old target until the app was
  restarted or the user signed in again. (2) A weight told to the coach did
  not refresh the profile on screen either, unless it also recomputed the targets. (3) The urine colour tapped yesterday
  stood as today's after midnight while the app stayed open, and a restored
  colour did not show. (4) The rest-day sheet said "Drink at least 3L of water"
  whatever the user's target was. (5) SAVE TARGET without a change stored the
  worked-out number as the user's own target, and from then on it no longer
  followed the weight.
concept: >
  water_target: the target on screen is the rule applied to the profile as it is
  now; the user's own target exists only when the user typed another number. The
  urine colour on screen is the one stored for today.
sot_registry_entry: water_target
writers:
  - { file: lib/features/home/providers/home_provider.dart, method: "WeightLogNotifier.logWeight (current_weight_kg through patchProfileWith)", line: 874 }
  - { file: lib/features/profile/providers/profile_provider.dart, method: "UserProfileNotifier.updateProfile / updateProfileIf (Edit Profile)", line: 107 }
  - { file: lib/core/services/water_target_service.dart, method: "setUserOverride (the user's own target)", line: 76 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "UrineColorNotifier.select -> HealthWriteService.logUrine", line: 492 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "waterTargetProvider (read once per sign-in before the fix)", line: 1863 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "UrineColorNotifier.build (read once per sign-in before the fix)", line: 470 }
  - { file: lib/features/train/screens/train/rest_day_sheet.dart, method: "_showRestDaySheet (a fixed 3L before the fix)", line: 6 }
  - { file: lib/features/home/widgets/water_quick_sheet.dart, method: "_EditWaterTargetSheet, SAVE TARGET", line: 481 }
hive_key_prefix: "profile, water_target_override_ml (userBox); urine_color_<IST date> (healthBox)"
hive_key_formula: "userBox.get('profile'); userBox.get('water_target_override_ml'); healthBox.get('urine_color_${istDateStr(DateTime.now())}')"
sync_methods: none
restore_methods: "none changed; the two providers watch restoreCompletedTickProvider"
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/water_target_refresh_behavioral_test.dart
related_bugs: [11bcfb, d2f7b8, 3f8d1c, w7r4c3]
recurrence: >
  Not a recurrence of 11bcfb / d2f7b8 (a hard-coded 3000 instead of the target):
  those moved the readers onto waterTargetProvider, and this is that provider
  never being told of a change. One site is their kin: d2f7b8 listed the rest-day
  tip as "advice copy, reviewed, unchanged"; it is changed here, because a tip
  that states another amount than the app's own target is a second number for one
  thing. w7r4c3 is the weight sheet's invalidation order; its rule (invalidate
  after the put) is kept and now holds for the chat too.
ist_handling: >
  The colour's key is the IST date, unchanged. The day change reaches the
  provider through calendarWeekProvider, which the midnight rollover already
  invalidates (day_rollover_service.dart, not touched); only the day of its
  "today" cell is watched.
cross_account_guard: >
  Both providers still return the empty value on the '<anon>' token before any
  other read (a2d9f4). logWeight refreshes the profile only when it wrote, and it
  writes only while the owner is unchanged.
provider_invalidations: >
  logWeight: ref.invalidate(userProfileProvider) when it wrote and no recompute
  ran (a recompute already invalidates it); the weight sheet's own copy of that
  line is removed. waterTargetProvider watches the three profile fields the rule
  reads and the restore tick; urineColorProvider the IST day and the restore tick.
telemetry_op_types: >
  None.
forbidden_patterns_checked: >
  `\bwaterMl\s*[><=!]=?\s*3000` and `const ... water ... = 3000` (registry) absent;
  grep "3L" / "3 L" / "3000" near water over lib/: the tip was the last one shown
  to the user (PatternDetector's 2000 ml for 3 days is an alarm, not a target).
proposed_fix: >
  The two providers watch what they are worked out from; logWeight refreshes the
  profile for every caller; the tip reads the target; an unchanged SAVE writes
  nothing. Known effect: the target now moves with each weigh-in as weighed (35 ml
  per kg), not with the 7-day mean the calorie targets use; before, the same number
  appeared at the next start.
regression_test_planned: >
  test/contracts/water_target_refresh_behavioral_test.dart (real Hive, the real
  providers listened to as a mounted screen does: a weigh-in with and without a
  recompute, an Edit Profile save of the days and of the lifestyle, a restore, the
  user's own target, a weight told to the coach; the colour on a new day, on a week
  refresh within the day, after a restore); test/contracts/water_target_typing_test.dart
  (SAVE without a change stores nothing); test/contracts/train_logged_so_far_behavioral_test.dart
  (the tip states the user's 3.7 L). 12 mutants, one per clause of the fix (each
  watched field, each trigger, the whole week instead of the day, SAVE always and
  never writing, the fixed tip): all red.
impact_analysis: >
  Two providers gain triggers and stay the same type, so no reader changes. The
  target is rebuilt when one of three profile fields changes value, not on every
  profile write (select compares the record). The colour is rebuilt once a day and
  after a restore. userProfileProvider is now also refreshed by a chat weigh-in;
  the weight sheet refreshed it before. No write is added; one write is removed
  (the unchanged SAVE). No stored value changes its meaning.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "nutrition_provider.dart, home_provider.dart, weight_log_sheet.dart, water_quick_sheet.dart, rest_day_sheet.dart" }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the behavioral tests write and read the real profile, override and urine rows" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "Display and local triggers only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "Display and local triggers only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "None." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "None; the coach states no water target." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "The stored profile['water_target_ml'] is unchanged." }
---

# The water target and the urine colour stayed at what they were first read as

`waterTargetProvider` and `urineColorProvider` watched the sign-in token and nothing else, so each was read once per sign-in. The rule behind the target reads the weight, the lifestyle and the training days; the colour belongs to a day. Neither change reached the screen.

| Way in | Before | Now |
|---|---|---|
| weigh-in, weight sheet | old target until a restart | at once |
| weigh-in, told to the coach | old target, and the old profile unless the diet targets were recomputed | at once |
| Edit Profile: weight, lifestyle, training days | old target | at once |
| restore | old target | at the restore tick |
| midnight, app open | yesterday's colour as today's | none, until the user taps one |
| SAVE TARGET with the shown number | frozen as the user's own target | closes, writes nothing |

Only the day is watched on the week strip, not the whole week: the strip is rebuilt after every workout write, and a rebuild between a tap and its queued write would have read the old row and dropped the tap (review round 2, F11). The restore tick has the same window of a few milliseconds, once a start; that is accepted.
