---
bug_id: d7a701
date: 2026-12-18
batch: oi701-vegan-tags
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Eight library foods are tagged vegan in the app's food list (assets/data/food_database.json) and in the cloud food_database although their usual recipe or label holds an animal product: Ferrero Rocher (milk chocolate), Winkies Fruit Cake (egg and milk solids), Worcestershire Sauce (anchovy), Kimchi (fish sauce or salted shrimp), Thai Green, Red and Yellow Curry (fish sauce or shrimp paste in the curry paste) and Imarti (often fried in ghee). The app's food search and the coach's meal suggestions both offered them to a vegan user. Found 2026-12-18 while reading the cloud table's 626 vegan names for OI-699 step 2; no user report.
concept: OI-701. The coach and the app agreed (rule 25 held through _shared/diet_filter.ts and its fixture); the tag was wrong on both sides. Founder decision in chat 2026-12-18 ("all 6", the six items as asked; the Thai curries item is three rows): a food tagged vegan must be vegan in its usual form, so all eight rows become is_vegan false. is_veg stays true on all eight (the question was the vegan tag only).
sot_registry_entry: coach_food_type_filter
writers:
  - { file: assets/data/food_database.json, method: "eight rows is_vegan false (F0591, F0779, F0780, F0781, F1063, F1189, F1222, F1364); the first flip, F0591's is_vegan", line: 15313 }
  - { file: lib/core/services/seed_service.dart, method: "_foodLibraryVersion 13 (an installed food box re-seeds and putAll overwrites the eight rows)", line: 288 }
  - { file: supabase/migrations/214_doubtful_vegan_tags.sql, method: "the cloud change: is_vegan false on the eight cloud ids, each row guarded (the reviewed draft, applied 2026-12-18 as migration 214)", line: 15 }
readers:
  - { file: lib/features/nutrition/services/diet_plan_food_search.dart, method_or_widget: "searchPassesFoodType: a row whose is_vegan is false never reaches a vegan (the food search, the Diet chart's Search any food)", line: 144 }
  - { file: supabase/functions/_shared/diet_filter.ts, method_or_widget: "passesFoodType: the server port; is_vegan false refuses a vegan", line: 136 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method_or_widget: "defaultHandler: the library query filters is_vegan for a vegan, then passesFoodType", line: 419 }
hive_key_prefix: none
hive_key_formula: "none (the food box rows are keyed by the asset id; putAll at food_library_version 13 overwrites the eight rows)"
sync_methods: [none]
restore_methods: [none]
cloud_table: food_database
cloud_columns: [is_vegan]
contract_test_path: test/contracts/server_diet_filter_parity_test.dart
related_bugs: [b5c599]
recurrence: >
  Same class as b5c599 (migration 212, 2026-12-18): a vegan tag on a library row that holds an animal product. That fix corrected the five rows whose NAME gave it away (dairy or honey words); these eight carry no such word, which is why no name rule caught them and why each needed a judgement about the recipe (taken by the founder). The known-good fix is applied the same way: the asset with a seed bump, the cloud by a guarded data migration reviewed as a draft, the shared fixture re-recorded. Not checked row by row: the asset's remaining 630 vegan tags (638 before this change, minus the eight; stated on OI-701).
ist_handling: not_applicable (no date logic).
cross_account_guard: unchanged (the library is shared data).
provider_invalidations: none (the search is a pure function over the food box; the seed bump re-seeds it at the next launch).
telemetry_op_types: none.
forbidden_patterns_checked: >
  No name rule was added for these foods (a word list cannot tell vegan kimchi from fish-sauce kimchi; the tag decides, as in the app). is_veg is not touched: whether fish-sauce curries or anchovy sauce are vegetarian was not asked and is not changed here. The cloud change touches is_vegan only and aborts as a whole if any row is missing or already not vegan.
proposed_fix: >
  App: the eight asset rows is_vegan false; _foodLibraryVersion 12 -> 13 so an installed food box re-seeds. Coach: the diet filter fixture (_shared/testdata/diet_filter_fixture.json) re-recorded from the app's code (RECORD_DIET_FILTER_FIXTURE=1), so the port's library rows equal the asset's. Cloud: supabase/migrations/214_doubtful_vegan_tags.sql (the reviewed draft copied byte for byte: the migration-212 pattern with the eight ids, rehearsed by test/sql/doubtful_vegan_tags_local.sh), applied live 2026-12-18 18:39 IST on the founder's go; read back 630 vegan rows, equal to the asset.
regression_test_planned: >
  test/contracts/food_library_v4_upgrade_behavioral_test.dart (a v12 box holding the eight vegan tags ends at v13 with them not vegan and still vegetarian; every earlier upgrade case now ends at v13; a v13 box is not re-seeded), test/contracts/server_diet_filter_parity_test.dart (the eight rows are not vegan, stay vegetarian and never pass the vegan filter; the asset's vegan count 630), test/contracts/doubtful_vegan_tags_draft_pin_test.dart (the draft's whole text, its ids equal the eight asset rows' cloud ids, the rollback), test/sql/doubtful_vegan_tags_local.sh (10 checks in local docker).
mutation_proof: >
  Run 2026-12-18. Seed: _foodLibraryVersion left at 12 reddens the v12 to v13 case and the version-constant test (the case reads the real seedIfNeeded). Draft pin test: one id changed, the AND is_vegan = true guard dropped, the lock timeout dropped, a second column set (is_veg = false): each red (1 of 6). Rehearsal: the guard dropped gives 3 FAIL lines (an already-false row no longer aborts, an abort leaves a change, a second apply succeeds). Parity: the asset's vegan count is asserted (630); the new eight-row test reads the asset and the app's own filter.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "asset rows and the seed version; flutter analyze of the whole project clean." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "food_library_v4_upgrade_behavioral_test.dart: a v12 food box with the eight rows tagged vegan ends at v13 with them is_vegan false, is_veg true, through the real SeedService.seedIfNeeded." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no schema change; food_database.is_vegan exists." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only SELECT 2026-12-18 (after the OI-700 insert, migration 213 on branch oi700-apply): the eight rows present by name and cloud id, is_veg true, is_vegan true; 1,444 rows, 638 vegan. The apply line is written by the apply commit." }
  - { tier: 5, name: migrations_applied, status: verified, evidence: "the cloud change is a draft under test/sql/ in this PR; its numbered migration and ledger entry land with the apply." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no function code changes; the fixture is test data; suggestMeal reads the cloud table, so the coach follows the cloud change with no deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron reads the vegan tag." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no access change." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret or switch." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "the diet filter fixture is written from the app's code and read by the Deno port test (diet_filter_test.ts and the suggestMeal tests: 557 passed in the author's run over _shared/diet_filter_test.ts and _shared/tools/__tests__/; review round 1 ran all of _shared/tools: 562 passed): the app's asset and the port's library rows carry the same eight tags." }
impact_analysis: >
  The two sides move at different times. The coach's meal suggestions stop offering the eight to a vegan at the cloud apply (right after this merges). The Android app's food search and the Diet chart's Search any food stop at the next APK install, so for days or weeks the Android app still offers them while the coach does not. The web app changes at its next deploy, which may come before the apply; in that window the web app no longer offers them while the coach still does (minutes to hours, the same direction as a user with v13 before the apply). A diet plan already generated keeps any of the eight it holds until it is regenerated (plans hold food ids, not tags; none of the eight is in the curated catalog). A vegan who knows a particular brand or recipe is vegan can still log it by hand. Nobody else sees a change (is_veg stays true, so vegetarians keep them). The asset's vegan count goes 638 -> 630; the cloud's follows at the apply.
---

# Eight doubtful vegan tags

See the front matter. Founder decision in chat 2026-12-18. Plan: `docs/plans/coach-one-rule-batch5.md` (section OI-701).
