---
bug_id: 9c1e4b
date: 2026-12-07
batch: units-1-3-web-checks (unit 3, OI-652)
status: fixed
blast_radius: account
symptom: >-
  A custom food created at 16:50 IST on the founder's phone was stored in the cloud as 16:50 UTC (11:20 UTC on the server's clock), a row dated 5.5 hours in the
  future. NutritionWriteService stamped created_at with DateTime.now().toIso8601String(): the phone's local time with no offset, which PostgREST reads as UTC.
  The same stamp went into a saved meal. The coach reads the newest 200 saved foods by created_at (saved_foods.ts), so a future-dated row sorts first; and the
  client's own readers compare the stamps as strings, so after a fix of the writer alone a UTC "Z" string and an old local string would no longer order by instant.
concept: custom_food_mutations
sot_registry_entry: custom_food_mutations (description paragraph OI-652; the writer and the three readers re-ranged)
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "saveMealPreset (saved meal created_at)", line: 979 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "_upsertCustomFoodLocked create branch (created_at)", line: 1294 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "_upsertCustomFoodLocked edit branch (created_at fallback of a row that had none)", line: 1388 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomFood (sends created_at verbatim; unchanged)", line: 505 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method_or_widget: "_ownFoods collapse of rows sharing an id and the newest-first sort", line: 86 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "edit winner choice (the row whose created_at the edit keeps)", line: 1339 }
  - { file: lib/features/nutrition/services/diet_plan_food_search.dart, method_or_widget: "_newestOwnById", line: 111 }
  - { file: supabase/functions/_shared/saved_foods.ts, method_or_widget: "newest 200 saved foods by created_at (a real timestamptz; not changed)", line: 314 }
hive_key_prefix: custom_food_
hive_key_formula: "customBox['custom_food_<ms>'] and nutritionBox['saved_meal_*']: created_at is now an absolute UTC instant ending in Z; no key changes"
sync_methods:
  - none changed (the push sends the stored string verbatim)
restore_methods:
  - none changed (a cloud row already carries an offset)
cloud_table: user_custom_foods, user_saved_meals
cloud_columns: [created_at]
contract_test_path: test/contracts/custom_food_created_at_utc_behavioral_test.dart
ist_handling:
  - created_at is an INSTANT, not a day key: stored as UTC with Z (docs/naming_conventions.md, an _at field is an absolute UTC instant); date keys stay IST
  - the zone-dependent assertions are gated on a non-zero offset and say so; the unconditional ones (ends in Z, isUtc) fail pre-fix in every zone, UTC included
provider_invalidations:
  - none
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: no key, owner check or scope changed; the writer keeps its lock and owner guards."
forbidden_patterns_checked:
  - { pattern: "'created_at':.*DateTime\\.now\\(\\)\\.toIso8601String\\(\\)", absent: true, scope: "the custom food and saved meal writers of NutritionWriteService (siblings in other files are filed in the sibling OI)" }
proposed_fix: >-
  New helper utcInstantStamp(now) = now.toUtc().toIso8601String() (custom_food_rules.dart) used by the three writers. New reader rule
  compareCustomFoodCreatedAt(a, b): both parse -> the instants compare; one parses -> the parsed one is newer; neither -> the old string rule. The three
  readers use it with their operators and tie rules unchanged. NO push-time heal of a legacy stamp (rejected in plan review round 2: a changed fingerprint
  makes the row look like an unpushed local edit, so another device's newer edit is never adopted, and it re-pushes the whole stale row over it; it is also
  not sticky). Existing cloud rows are left as they are (parked, store launch).
regression_test_planned:
  - test/contracts/custom_food_created_at_utc_behavioral_test.dart (real Hive: create, saved meal and an edit of a row with no stamp store a UTC stamp; an edit of a stamped row keeps it byte for byte)
  - test/contracts/custom_food_created_at_compare_test.dart (the helper and the comparator with fixtures built from the runtime zone; the three readers, including an equal-instant case Z against +00:00)
  - test/sync/custom_food_created_at_push_shape_test.dart (push shape: writer-stamped rows go out with Z; a legacy no-offset row verbatim and pushed once; an offset-bearing row verbatim)
  MUTATION PROOF (self-attested; the runner is in the session scratchpad, match count asserted before every run, the file restored after): ten mutants, all red: the stamp helper made local, each of the
  three writers back to now.toIso8601String(), the repository collapse and the sort back to a string compare, the edit-winner choice back to a string compare, the diet search back to a string compare, the
  repository >= 0 flipped to > 0, the comparator ignoring the instant, and a push-time rewrite of created_at (both projections).
related_bugs:
  - f3d704  # the completion tile's created_at: the same class (a local stamp with no offset ordered against UTC), fixed by stamping UTC at the writer
  - 0addc4  # OI-579: adopting another device's edit compares NORMALISED content because the cloud returns +00:00 where the writer stored local time
recurrence: |
  Recurrence of f3d704's class (DateTime.now().toIso8601String() into an _at field, compared as a string or read as UTC by Postgres) and of c2b7e4 before it.
  The known-good fix applied: stamp UTC with Z at the writer, and make the ordering readers parse. The other writers of the class (workout_repository.dart
  custom exercise and template created_at, diet_plan_screen.dart, auth_session_bootstrapper.dart, health_write_service.dart, app_notification.dart,
  simulation_service.dart) are different tables and not the founder-approved OI-652; they are filed as ONE new OI together with the idea of a gate (there is none for this
  shape today, which is why the class recurs a third time).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "custom_food_rules.dart, nutrition_write_service.dart, food_repository.dart, diet_plan_food_search.dart; flutter analyze --no-fatal-infos: no warning or error." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the behavioral test writes and reads real customBox and nutritionBox rows (create, saved meal, edit with and without a stamp)." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "user_custom_foods.created_at and user_saved_meals.created_at are timestamptz (live information_schema read-only query, project dedsavbjuwgarrhphgnl, 2026-12-07); no change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "the founder's check measured 16:50:14.938+00 stored at a server clock of 11:20 UTC; existing rows stay (parked, store launch, every account is a testing account)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed; saved_foods.ts orders a real timestamptz and is right for every new row." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the push-shape test drives SyncService against the stub server and reads the body the cloud would receive." }
impact_analysis: >-
  New foods and saved meals are stamped in UTC from the next build; the coach's newest-200 read is right for them. A row already stored keeps its stamp (a local string on the phone that wrote
  it, a future-dated instant in the cloud); the new comparator reads the local string as the READING phone's local time, which is right for the only phone that holds one. Which of two same-name rows
  survives a restore (restore reads by created_at ascending) is unchanged for rows already stored. No count, streak or price changes. Reaches users with the next APK or web deploy; no device check
  is owed beyond creating a food and reading its created_at in the cloud.
---

# A custom food's created_at was the phone's local time stamped as UTC (OI-652, 9c1e4b)

## Root cause
`NutritionWriteService` stamped `created_at` with `DateTime.now().toIso8601String()` for a custom food (create, and the edit of a row that had none) and for a saved meal
(`nutrition_write_service.dart:979`, `:1294`, `:1388` after the fix). The string has no offset. The push sends it verbatim (`sync_community.dart:505`), and PostgREST reads a `timestamptz`
with no offset as UTC. Readers that order by it compared strings (`food_repository.dart:86`, `nutrition_write_service.dart:1339`, `diet_plan_food_search.dart:111`), which is right only while every
stamp is in the same representation.

## Fix
`utcInstantStamp` at the three writers; `compareCustomFoodCreatedAt` at the three readers; the push is unchanged (a heal was rejected, see the plan).

## Tests
See `regression_test_planned`. The behavioral file asserts `endsWith('Z')` and `isUtc` unconditionally (red pre-fix in every zone) and the instant only under a non-zero offset (the CI zone is IST).
