---
bug_id: d2f7b8
date: 2026-12-01
batch: gate50-pattern-decode
status: fixed
blast_radius: account
symptom: >
  The Profile "Daily goals" Water dot turned green at a fixed 3000 ml while
  Home's water quick action, the hydration card and the nutrition history
  judge the same intake against the user's own water target (2500-4000 ml,
  computed from weight / training days / lifestyle, or the user's override).
  A 70 kg user (target 2500) at 2600 ml saw water done on Home and not done on
  Profile; a user with a 3500 ml target at 3000 ml saw the reverse. Found by
  the decoded Gate 50 pattern (c4e9a1), not reported by a user.
concept: >
  water_target: every surface that says whether today's water is done uses the
  user's target, through one rule (waterGoalMetProvider).
sot_registry_entry: >
  water_target (readers: waterGoalMetProvider added; daily_completion.dart
  added; home_screen.dart reads waterGoalMetProvider).
writers:
  - { file: lib/core/services/water_target_service.dart, method: "currentTargetMl / computeFromProfile / setUserOverride", line: 29 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "waterTargetProvider (the target) and WaterIntakeNotifier (the intake)", line: 1770 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "waterGoalMetProvider (new: intake >= target)", line: 1781 }
  - { file: lib/features/profile/screens/profile/daily_completion.dart, method: "_buildDailyCompletionInner (was waterMl >= 3000)", line: 23 }
  - { file: lib/features/home/screens/home_screen.dart, method: "_buildQuickActions water state (was its own waterMl >= waterGoalMl)", line: 671 }
hive_key_prefix: "water_target_override_ml (userBox), water_ml_<IST date> (healthBox)"
hive_key_formula: "userBox.get('water_target_override_ml'); healthBox.get('water_ml_${istDateStr(DateTime.now())}')"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/water_target_behavioral_test.dart
related_bugs: [11bcfb, c4e9a1]
recurrence: >
  Recurrence of 11bcfb (2026-05-04): that fix listed "4 hardcoded 3000-ml sites"
  and moved them to waterTargetProvider; the Profile daily-goals dot was a fifth
  site it missed, and its source-grep test listed only two files. The comment
  "All 4 hardcoded 3000-ml sites watch this" (nutrition_provider.dart) is
  corrected. Founder ruling (c) one rule: Home and Profile now read the same
  provider instead of two copies of the comparison.
ist_handling: >
  The intake key is the IST date (WaterIntakeNotifier, istDateStr); unchanged.
cross_account_guard: >
  waterTargetProvider / WaterIntakeNotifier serve the floor / 0 on the '<anon>'
  token (a2d9f4); waterGoalMetProvider inherits it (tested: signed out -> not
  done, no throw).
provider_invalidations: >
  None new: waterGoalMetProvider watches the two providers, which are already
  invalidated on a target change and an intake write.
telemetry_op_types: >
  None.
forbidden_patterns_checked: >
  `\bwaterMl\s*>=\s*3000` (registry, now live: c4e9a1) absent; the 3000
  source-grep in water_target_writer_to_reader_test.dart now lists
  daily_completion.dart. rest_day_sheet.dart:57 "Drink at least 3L of water" is
  advice copy, not a target comparison: reviewed, unchanged.
proposed_fix: >
  waterGoalMetProvider (intake >= target) in nutrition_provider.dart; the
  Profile dot and the Home quick action both watch it.
regression_test_planned: >
  test/contracts/water_target_behavioral_test.dart (real Hive: target 3500 +
  3000 drunk -> not done; target 2500 + 2600 -> done; exactly the target ->
  done, one under -> not; signed out -> floor, not done);
  test/contracts/water_target_writer_to_reader_test.dart (Home and Profile
  watch the one rule; daily_completion.dart in the 3000 list).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "daily_completion.dart, home_screen.dart, nutrition_provider.dart" }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "behavioral test reads the real override and intake keys" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "Display only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "Display only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "None." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "None." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "Display only." }
impact_analysis: >
  Display only: the Profile daily-goals ring and Water dot now agree with Home
  for every target. No stored value changes. Reaches users with the next APK.
---

# The Profile daily-goals water dot used a fixed 3000 ml

## Mutations (rule 21)

| # | Mutant | Tests red |
|---|---|---|
| W1 | Profile back to `waterMl >= 3000` | 2 |
| W2 | the rule `>` instead of `>=` | 2 |
| W3 | the rule ignores the target (3000) | 4 |
| W4 | Home back to its own comparison | 1 |
