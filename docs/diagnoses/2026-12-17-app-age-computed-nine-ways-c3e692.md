---
bug_id: c3e692
date: 2026-12-17
batch: coach-one-rule-b3
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The app computed the user's age in nine places with three different parsers. The coach snapshot sent age 0 for a missing date of birth and any number (negative, 130) for a bad one, so the coach's adult-only supplements passage could read a 0; the stat snapshot stored the same unchecked number in the cloud; six target calculations each repeated the arithmetic.
concept: Rule 25 (coach and app use one rule), OI-692. Several copies of the age rule inside the app; the coach read one of the unchecked ones.
sot_registry_entry: ai_snapshot_building
writers:
  - { file: lib/core/utils/age_years.dart, method: "ageYearsOn (moved here from diet_supplements_rule.dart, which re-exports it): the app's ONE age computation", line: 37 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext profile.age = ageYearsOn(dob, <the IST date of nowWall()>), ABSENT when null (was _calculateAge: 0 or unchecked)", line: 149 }
  - { file: lib/core/services/stat_snapshot_service.dart, method: "age_years = ageYearsOn (three sites; the private _ageFromDob is deleted)", line: 214 }
readers:
  - { file: supabase/functions/_shared/captain_manual.ts, method_or_widget: "the supplements passage: snapshot.profile.age is 18 or more, absent = off", line: 439 }
  - { file: lib/core/utils/nutrition_targets_resolver.dart, method_or_widget: "resolveBaseMacroTargets: ageYearsOn, no usable age = 25 (its own fallback, kept)", line: 82 }
  - { file: lib/features/profile/services/profile_target_recompute.dart, method_or_widget: "recomputeDerivedTargets: ageYearsOn, no usable age = no recompute (kept)", line: 115 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile']['date_of_birth'] (unchanged)"
sync_methods: [none]
restore_methods: [none]
cloud_table: user_stat_snapshots
cloud_columns: [age_years]
contract_test_path: test/contracts/age_years_one_rule_test.dart
related_bugs: [c2e614, c3f2d8]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a second copy of an app rule on the server. Not a recurrence of one earlier bug (docs/diagnoses/INDEX.md searched 2026-12-17). Known-good fix: one port or one text source, held to the app by a fixture or a parity test both sides read.
ist_handling: the snapshot's age is counted on the IST day (the IST date of nowWall()); the other sites keep the clock they had (DateTime.now() or the caller's now).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  Each site keeps its OWN answer to no usable age, measured before the change: user_repository and the targets resolver 25 (also for under one year), onboarding_provider 25 (two sites), profile_target_recompute no recompute, plan_screen the route's age else 30. The only behaviour changes: a date of birth that gives 120 years or more, a future date, or a shape the strict date pattern refuses now takes the site's no-usable-age path instead of a raw number. The shapes the app writes (yyyy-MM-dd, toIso8601String with or without Z) all pass the pattern. plan_screen's DateTime route value is read as its calendar date. The date pickers and the legacy fallback that build a date FROM an age are not age computations and are listed by name in the test. No test expected age 0 in the snapshot; docs/snapshot_contract.yaml marks the key optional.
proposed_fix: >
  ageYearsOn in its own file; the snapshot, the stat snapshot and six target sites call it.
regression_test_planned: >
  test/contracts/age_years_one_rule_test.dart: (1) a scan of every Dart file under lib/ (comments stripped): none but age_years.dart subtracts from a year, except six named date builders, with a positive control; (2) the built coach snapshot's profile.age equals ageYearsOn for four dates and is absent for six refused inputs, and the birthday turns at 00:00 IST; (3) the two pure target functions agree for both stored shapes and take their own path for a refused date. MUTATION PROOF (self-attested, each applied once, match count 1, restored): the snapshot line changed to a 0 fallback on the device clock: 3 tests red (the source pin, the absent-age case, the IST case); the resolver's guard changed from > 0 to >= 0: 1 test red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "nine sites call one function; flutter analyze of lib/ clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key or shape changes; the profile's date_of_birth is read as before." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function bytes change." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the snapshot key the manual reads is built by the app's one rule; absent is the manual's stated off state." }
impact_analysis: >
  The coach never reads age 0 or an impossible age. A profile with an impossible date of birth gets the default-age targets instead of targets for a 130-year-old. Ships with the next APK.
---

# One age rule in the app (the coach snapshot, the stat snapshot, the targets)

See the front matter.
