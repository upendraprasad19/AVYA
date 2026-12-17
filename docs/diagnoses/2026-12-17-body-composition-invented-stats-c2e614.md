---
bug_id: c2e614
date: 2026-12-17
batch: coach-one-rule-b2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The AI body-fat estimate was prompted with an age one year too high for a user whose birthday is later this year (the
  screen sent year minus birth year), and with 70 kg, 170 cm, male and 25 for a profile that lacked those values; the function
  itself defaulted an absent gender to male and an absent age to 25. The model was told a stranger's stats as measurements.
concept: Rule 25, OI-614. The app has one age rule (ageYearsOn); the request used another and invented the rest.
sot_registry_entry: user_preferences_coaching_notes
writers:
  - { file: lib/features/profile/services/body_composition_stats.dart, method: "bodyCompositionStatsOf, the new pure request-stats rule", line: 21 }
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method: "the assess flow sends bodyCompositionStatsOf(profile, DateTime.now())", line: 1928 }
  - { file: lib/shared/repositories/user_repository.dart, method: "assessBodyComposition(stats:) spreads the present keys into the body", line: 1509 }
readers:
  - { file: supabase/functions/_shared/body_stats_line.ts, method_or_widget: "bodyStatsLine, the new port: prints what was sent, an absent stat as unknown", line: 47 }
  - { file: supabase/functions/assess-body-composition/index.ts, method_or_widget: "the prompt calls bodyStatsLine(body); no default in the destructuring", line: 112 }
  - { file: lib/core/utils/diet_supplements_rule.dart, method_or_widget: "ageYearsOn, the app's one age rule", line: 39 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile'] keys current_weight_kg, height_cm, gender, date_of_birth; read only."
sync_methods: [none]
restore_methods: [none]
cloud_table: user_preferences
cloud_columns: [coaching_notes]
contract_test_path: test/contracts/body_composition_stats_parity_test.dart
related_bugs: [c9bc6a, c2e613]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule). Known-good fix: a _shared/ port the surface imports, one fixture both sides' tests read. The invented-fallback shape also appeared as cadence.plan_target (an invented 4, c2e613, same batch). Two more app age
  functions differ from ageYearsOn (the coach snapshot's _calculateAge and the stat snapshot's _ageFromDob): filed as OI-692.
ist_handling: the age is ageYearsOn(dob, DateTime.now()), as its existing callers call it (the device's date).
cross_account_guard: unchanged: the result is still written under the owner captured at the start of the flow.
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  index.ts keeps .select("coaching_notes"), JSON.parse and .upsert( (pinned by
  user_preferences_coaching_notes_writer_to_reader_test.dart) and its geminiChat / lastError / retries call (pinned by its own
  tests). _num and the OI-47 comment moved with the sentence; a non-string gender still goes through sanitizeIdentifier. Weight
  and height are stored in kg and cm (lbs are display only). Nothing else read the two defaults (no validation, log or stored
  result). A source pin in index_test.ts forbids a default returning to index.ts, which the port's own test cannot see.
proposed_fix: >
  App: send weight_kg and height_cm only for a positive finite stored number, gender only for a non-blank string, age only
  when ageYearsOn gives one. Server: the "User stats" sentence is bodyStatsLine(body): the sent value, or unspecified (gender)
  / unknown (a number). Registry row pinned; an older app build's invented values are an own: row (the server cannot tell an
  invented 70 from a stored one).
regression_test_planned: >
  supabase/functions/_shared/testdata/body_composition_stats_fixture.json read by
  test/contracts/body_composition_stats_parity_test.dart (profile -> request stats, and a source pin on the screen and
  repository) and supabase/functions/_shared/body_stats_line_test.ts (request -> sentence); the index.ts source pin;
  test/contracts/body_composition_refusal_behavioral_test.dart updated to the new signature. MUTATION PROOF (self-attested,
  applied once, match count 1 each, restored): Dart age back to the year difference: 2 tests red; age = 25 restored in
  index.ts and "unknown" -> "25" in the port: 7 Deno tests red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the request stats rule, the screen call and the repository signature; flutter analyze clean; profile test folders green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the profile is read only; the stored result path is unchanged." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 12:43 IST from the merge commit 93bb4a4ed (PR #546): assess-body-composition v28; the live files equal the merge commit file for file (decoded multipart body) and the function answers its own 401 to an anon bearer. Rollback point: the previous live version, found equal to main before the merge." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "not a cron function." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the Gemini call is unchanged; only one sentence of its prompt." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture: the profile gives the request the app sends, and that request gives the sentence the server prompts with." }
impact_analysis: >
  A user near a birthday is prompted with the right age; a user with an incomplete profile gets an estimate from the photo
  alone, with the missing stats stated as unknown. Older app builds keep sending their invented values until the next build.
---

# Body-composition estimate: the user's real stats, or unknown

See the front matter.

## B-pass (review docs/reviews/a41a62b2b-review.md)

B-pass F7: a fixture case pins that a gender stored with outer spaces is sent trimmed.
