---
bug_id: c1f7a3
date: 2026-12-23
batch: as4b1-water-target
status: fixed
blast_radius: account
symptom: >
  The daily water target adds water for people who are on their feet at work or have
  a physical job. Nobody ever got it. Found on 2026-12-23 while checking the target's
  numbers for the founder (not reported by a user): of the 50 test accounts, 23 are
  stored as lightly_active and 2 as very_active_job, and the rule looked for active
  and very_active.
concept: >
  water_target: the addition for daily life is read in the words the profile stores.
sot_registry_entry: water_target
writers:
  - { file: lib/features/onboarding/screens/plan_screen.dart, method: "_onReportForDuty (BmrCalculator.lifestyleFromActivityLevel)", line: 555 }
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "completeOnboarding (lifestyle_activity)", line: 464 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method: "_buildLifestyleSelector / _save", line: 1170 }
  - { file: supabase/functions/daily-snapshot/index.ts, method: "mergeCoachingNotes (the coach's extraction, into user_profile)", line: 499 }
readers:
  - { file: lib/core/services/water_target_service.dart, method: "computeFromProfile (compared with active / very_active before the fix)", line: 63 }
  - { file: lib/core/utils/bmr_calculator.dart, method: "resolveActivityLevel (reads the stored words, was right)", line: 48 }
hive_key_prefix: "profile (userBox)"
hive_key_formula: "userBox.get('profile')['lifestyle_activity']"
sync_methods: none
restore_methods: none
cloud_table: user_profile
cloud_columns: "lifestyle_activity (read), water_target_ml (a mirror nobody reads)"
contract_test_path: test/services/water_target_service_test.dart
related_bugs: [11bcfb, c8e4f1, f1b6d4]
recurrence: >
  Recurs as a class: a reader compares with words no writer stores, and its test uses
  the reader's words, so it passes. f1b6d4 is the nearest (the sign-up's preview read
  a key nobody wrote); memory feedback_fixture_seeded_with_readers_key_hides_drift.
  The earlier water bugs were a hard-coded number (11bcfb, d2f7b8) and a target that
  was not refreshed (c8e4f1), not this.
ist_handling: >
  None for this defect. The landing's training day is an IST day key read as the week
  strip reads it.
cross_account_guard: >
  Unchanged: the providers serve the empty value on the '<anon>' token.
provider_invalidations: >
  None new for this defect; waterNumbersProvider watches lifestyle_activity, as
  waterTargetProvider did.
telemetry_op_types: >
  None for this defect.
forbidden_patterns_checked: >
  grep "'very_active'" and "'active'" over lib/: left are the TDEE activity levels of
  BmrCalculator, which are another vocabulary (activity_level), and the word active as
  a subscription's status (razorpay_service.dart, subscription_service.dart,
  ai_snapshot_builder.dart).
proposed_fix: >
  The rule maps the three stored words: desk_job 0, lightly_active 300 ml,
  very_active_job 800 ml (founder, 2026-12-23), any other word 0. It lands with the
  founder's new rule (docs/plans/athlete-state-as4b1-water-target.md): 40 or 35 ml per
  kg up to 90 kg, at least 2.5 or 2.0 L, 500 ml more on a training day of the plan
  instead of for 4 or more days a week, at most 5 L.
regression_test_planned: >
  test/services/water_target_service_test.dart (rewritten: the words come from
  BmrCalculator.lifestyleFromActivityLevel, the writer's own mapping, and the reader's
  old words give nothing); test/profile/edit_profile_target_impact_test.dart (the job
  tapped and saved in the real Edit Profile); test/contracts/water_target_refresh_behavioral_test.dart
  (the profile the real onboarding saves).
  73 mutants over the whole landing, all red. The old words back in place of each new
  one redden the pure test and the real Edit Profile test. Five first survived and got
  a test: a stored own number outside its range, History's watch of the week alone, a
  day with no water target judged, the day sheet's target, the words of the hit rate.
impact_analysis: >
  With the new rule every user's target changes. The app has no release users (test
  accounts only). An own target is kept: its range grows from 2500..4000 to 2000..5000.
  The coach states no water target, and no server function reads one.
touched_layers_checked:
  - { tier: 1, status: fixed_in_this_batch, evidence: "water_target_service.dart computeFromProfile; the tests above" }
  - { tier: 2, status: verified, evidence: "real Hive: the profile written by onboarding and by Edit Profile is read by the rule" }
  - { tier: 4, status: verified, evidence: "read-only query 2026-12-23 over user_profile: desk_job 24, lightly_active 23, very_active_job 2, null 1 of 50" }
  - { tier: 6, status: verified, evidence: "grep water_target and water target over supabase/functions: no reader, no text; nothing deployed" }
  - { tier: 12, status: verified, evidence: "user_profile.water_target_ml is written by the profile push and read by nothing (grep lib, supabase)" }
---

# The water target never added anything for a job on your feet

`WaterTargetService.computeFromProfile` compared `lifestyle_activity` with `active` and
`very_active`. Those are TDEE activity levels (`BmrCalculator.activityMultipliers`), not
what the profile stores under that key: `desk_job`, `lightly_active`, `very_active_job`.
The rule was written on 2026-05-04 together with a test that used the same two words.

The fix reads the stored words. The size of the additions is the founder's (300 and
800 ml), decided with the rest of the rule.
