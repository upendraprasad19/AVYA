---
bug_id: e6b1f4
date: 2026-12-05
batch: ml-food-share
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6e (OI-590, part 1 of 2; founder programme of 2026-12-01). A food or drink measured in ml could not be shared
  for community review: `customFoodShareable` ended with an ml term (step 6b), and the sheet showed the share Switch off and
  disabled with the hint "A food or drink measured in ml can't be shared yet". The reason was real: the review list showed no
  unit (`get-community-review-items` selected none and `submissions_screen.dart` printed a literal "kcal/100g" for every food), so
  a reviewer would have judged a drink's numbers as per 100 g. The 4c approval-guard draft carried the same ml term, so an ml food
  would have been shareable and never approvable once sharing opened.
concept: >
  Bug class 2.189 (a unit the writer states and a downstream reader must carry), second half: 6b made the unit travel from the
  sheet to the cloud; 6e makes the reviewer's reader carry it and removes the restriction that existed only because it did not.
sot_registry_entry: custom_food_mutations
writers:
  - { file: lib/core/services/custom_food_rules.dart, method: "customFoodShareable(row, {unitSent}): no ml term; an ml row is refused only when its unit would not reach the cloud", line: 196 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "_upsertCustomFoodLocked: the EDIT call passes unitSent: unitOn on the merged row; the CREATE call passes unitSent: unitOn on the row plus the CHOSEN unit (its fields hold no unit key when the unit switch is engaged)", line: 1375 }
  - { file: supabase/functions/get-community-review-items/index.ts, method: "the food select gains weight_unit (code only: the deploy is the founder's own go)", line: 75 }
  - { file: supabase/migrations/201_custom_food_approve_guard_security_definer.sql, method: "the food UPDATE of the guard migration (applied 2026-12-05 as 201) has no ml term (it was a draft edited before the apply, not replaced by a second migration)", line: 36 }
  - { file: supabase/functions/promote-community-item/index.ts, method: "promoteFoods (part 2b): the copy into food_database carries weight_unit 'ml' for an ml food and no weight_unit key for a gram food; isPromotableFood no longer skips ml", line: 156 }
  - { file: supabase/functions/_shared/serving_unit.ts, method: "servingUnitOf (part 2b): the one server rule, the port of customFoodServingUnit", line: 14 }
readers:
  - { file: lib/core/services/custom_food_rules.dart, method_or_widget: "customFoodReviewSubtitle(item): the ONE line a reviewer reads (kcal/100g, kcal/100ml, or kcal per 100 g or ml for an item with no weight_unit key)", line: 206 }
  - { file: lib/features/profile/screens/submissions_screen.dart, method_or_widget: "_CommunityReviewBodyState.build: the food row subtitle calls the rule", line: 469 }
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method_or_widget: "the share Switch, hint and review notice no longer special-case ml", line: 440 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method_or_widget: "both handlers select weight_unit and give each pick serving_unit; ONE note line when a final top pick is ml (part 2b)", line: 227 }
  - { file: lib/features/nutrition/providers/diet_serving_view_provider.dart, method_or_widget: "isLiquidFood asks customFoodServingUnit (part 2b: the app has one unit rule)", line: 47 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged ('custom_food_<ms>' from the writer, 'custom_food_<cloud id>' from the restore)."
sync_methods: [syncCustomItemsNow, pushCustomItemsForSyncDomain, _projectCustomFood]
restore_methods: [_restoreCustomFoods]
cloud_table: user_custom_foods
cloud_columns: "none added; weight_unit (live since migration 200) is now also SELECTED by get-community-review-items. since 2026-12-06 food_database has the column too (migration 202, part 2a, applied live: NULL = grams, 145 ml rows), read by suggestMeal and written by promoteFoods (part 2b)."
contract_test_path: test/contracts/custom_food_ml_share_behavioral_test.dart
related_bugs: [7d3f9a, a2d7c5, 6a7e2c]
recurrence: >
  Not a recurrence: a deliberate removal of the 6b restriction after its stated precondition (the review list carries the unit) is met.
  Same class as 2.189 in the sense that the unit had to reach a reader that stated grams; the fix here is the reader, the 6b fix was the writer.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: not_applicable — no owner-scoped write is added; the edit path keeps its existing lock and owner checks.
provider_invalidations: none added.
telemetry_op_types: none added.
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no second copy of the unit rule (the review label calls `customFoodServingUnit`);
  the Edge Function keeps its auth path (`getUser(token)`), the `.neq("user_id", callerId)` filter, the `.limit` and a user_id-free
  projection (the c7d4f1 pin stays green); no live write in this step (the migration is still a draft; the deploy and Part 2 are the
  founder's own go); no column is named that is missing live.
proposed_fix: >
  Part 1 (this branch): customFoodShareable loses its ml term and gains `unitSent` (an edit with the unit switch engaged keeps an ml
  row unshared, its unit would reach the cloud as grams); the sheet's Switch is enabled for ml with one review notice; the review
  list prints the unit through customFoodReviewSubtitle (an item with no unit key says "kcal per 100 g or ml", never grams, which
  covers the window before the Edge Function is redeployed); get-community-review-items selects weight_unit; the 4c guard draft,
  its pin and its rehearsal drop the ml term. Part 2 (blocked_on_user): food_database.weight_unit with a backfill of the library's
  ml rows, promote-community-item copies the unit and stops skipping ml, suggestMeal states the unit; design in OI-590.
regression_test_planned: >
  test/contracts/custom_food_ml_share_behavioral_test.dart (11: the rules, the review subtitle over g, ml, null, absent, oz and
  decimals, the one writer on real Hive for create, edit, an untouched pending ml row, the engaged-switch cells),
  test/widgets/custom_food_unit_sheet_test.dart (the Switch is enabled for ml, no hint, one notice, Save with the Switch on stores
  the food submitted), test/contracts/custom_food_approve_guard_migration_pin_test.dart (the whole text without the ml term),
  test/sql/custom_food_approve_guard_local.sh (39 checks: an ml food with ten approve votes IS approved). PRESENCE ONLY (labelled):
  test/contracts/community_review_unit_label_wiring_test.dart (the screen calls the rule over the item and keeps no literal
  "kcal/100g"; `_CommunityReviewBody` is private and `SubmissionsRepository` a singleton with no seam) and the new case in
  test/contracts/community_review_rls_context_c7d4f1_test.dart (the food select names weight_unit, the exercise select does not; the
  Edge Function binds Deno.serve at module scope). Repointed, never loosened: custom_food_unit_behavioral_test (the shareable rule,
  the unshared ml row now submits, the engaged edit stays false by `unitSent`), custom_food_unit_sheet_test.
  MUTATION PROOF (SELF-ATTESTED; helper script in the session scratchpad): 16 Dart mutants (13 from the build, 3 added by the B-pass fold: Y14 to Y16, plus Y13 re-aimed) and 1 SQL mutant, each applied once,
  the match count confirmed, the file restored from a backup copy after each run, every one RED: the ml term back in the rule; unitSent
  ignored; the edit call passing unitSent true; ml printing g in the subtitle; the absent key printing grams; the subtitle reading
  the wrong key; the sheet Switch disabled for ml; the hint shown for ml; the ml notice branch restored; the Edge Function select
  without the column; the screen with its own literal; contentChanged ignoring the unit (the regression guards' mutant); the CREATE
  call dropping unitSent (Y13) and the CREATE call judging the keyless row (Y14). SQL: the ml term re-added to the draft reddens the rehearsal (1 FAIL: an ml food was not approved).
  The old g-to-ml and ml-to-g withdrawal cases pass before and after (labelled regression guards).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "rule, both writer calls, sheet, review label, Edge Function source; 16 mutants red; whole-project flutter analyze clean of warnings and errors." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "real-Hive tests read the stored row back: submitted_to_db for create, edit, an untouched pending ml row, and the engaged-switch cells; no key is added or moved." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read-only SELECTs on dedsavbjuwgarrhphgnl 2026-12-05 by the author and two plan reviewers: user_custom_foods.weight_unit exists (text, nullable), service_role can select it; food_database had no unit column at part 1 (migration 202 added it on 2026-12-06: see the part 2 tier row below); backups/live_schema_columns.json lists weight_unit at user_custom_foods; check_schema_column_refs.dart passes." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-05: user_custom_foods 0 rows with weight_unit ml, 0 ml submitted, 0 approved ml; food_database 0 rows with source community; community_reviews 0 food votes. Nothing becomes stuck." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration is applied or added in Part 1 (the guard went live as 201 on 2026-12-05); Part 2a applied migration 202, see the part 2 tier row below." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "deno check --node-modules-dir=none passes on get-community-review-items and promote-community-item (a comment edit); NOTHING is deployed: the get-community-review-items deploy (additive, one column that exists live) is its own founder go and a precondition of any APK built from this branch; until then the client prints 'kcal per 100 g or ml' for every item." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "the Edge Function is a pure service-role read; user_custom_foods is own-only SELECT for clients; the anonymised projection (no user_id) is unchanged and pinned by the c7d4f1 test." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "trace: sheet Save (ml, Switch on) -> upsertCustomFood stores weight_unit ml, submitted_to_db true -> _projectCustomFood pushes both -> get-community-review-items (after the deploy) returns weight_unit ml -> SubmissionsRepository returns the map unchanged -> _load spreads it -> customFoodReviewSubtitle prints kcal/100ml. Before the deploy the key is absent and the label says 'per 100 g or ml'." }
  - { tier: 3, name: postgres_schema_part2, status: fixed_in_this_batch, evidence: "part 2a (2026-12-06): migration 202 added food_database.weight_unit (text, nullable, CHECK g or ml) and marked 145 ml rows; read back live: 1431 rows, 145 ml, no other value, md5 of the ml id|name pairs equal to the asset's; part 2b code reads and writes it (suggestMeal, promoteFoods); the deploys of ai-proxy v134 and promote-community-item v25 are not done (ledger B3b, B3c)." }
impact_analysis: >
  (1) DEPLOY ORDER: the Edge Function deploy of get-community-review-items is the founder's own go, additive, and a PRECONDITION of any
  APK built from this branch (no /build-apk before it); the web build deploys every push to main (vercel.json), so the enabled Switch
  reaches the web app at merge and the key-absent label ("kcal per 100 g or ml") covers the interval: safe but vague, and it shows for
  every food, g included, until the deploy. (2) A reviewer on an OLDER build prints "kcal/100g" for an ml row whatever the server sends
  (upstream_blocked, reopen when the store launch). (3) A pre-6b build has no ml rule at all and could already share an ml row restored
  from the cloud; the live trigger approves such a row unguarded; unchanged. (4) An approved ml food is locked (4c) and NOT copied into
  food_database: at part 1 promote-community-item still skipped ml (the library had no unit column; since part 2a and 2b it copies the unit, once deployed) and, as for every food, skips a food the trigger
  already approved (OI-620). (5) OI-621 widens: a re-shared food, g to ml included, is approved on the votes cast for its OLD content.
  (6) The 4c guard draft is no longer the twin of isPromotableFood; it is the twin of the client's customFoodShareable (per-100 g strict,
  stricter than the client, which also accepts a serving value). (7) BEHAVIOUR CHANGE pinned: an UNTOUCHED pending ml row (restored or
  from a pre-6b build) stays submitted on an edit; before it was withdrawn. (8) With disable_custom_food_unit engaged an edit of a stored
  ml row is NOT shared and an untouched pending ml row is withdrawn (unitSent), and an engaged CREATE of an ml choice stores a grams row
  and shares it as grams: 6b behaviour, unchanged. (9) Part 2 (the column, the backfill, the promotion copy, the coach) waits for the
  founder's apply and deploys; none of it is committed in that PR (correction 2026-12-06: the stated reason, that code naming food_database.weight_unit keeps Supabase Integration Tests red, was false; Part 2 is built on branch ml-food-share-part2, the migration first and the code after it, and only its deploys must follow the apply). 2026-12-06: part 2a is APPLIED (migration 202, version 20261206025647: food_database.weight_unit, 145 ml rows, read back live and through PostgREST); part 2b (the promotion copy, the coach serving_unit, the one unit rule) is built on the same branch (see the Part 2b section below); the two deploys remain.
---

# Share an ml custom food (programme step 6e, part 1)

## Writer / reader map

See the front matter. Before: the share rule and the sheet refused ml because no reader carried the unit. After: the review list reads the
unit through the one rule the sheet and the diet chart already use, the restriction is gone, and the only ml row still refused is the one
whose unit the push would not send.

## Why `unitSent` exists, and why BOTH writer calls pass it

With `disable_custom_food_unit` engaged the writer writes no `weight_unit` key and the push omits it. On an EDIT the merged row still holds
a STORED ml unit, so the share decision sees ml while the cloud would see grams: that row must not be shared. On a CREATE the row holds a
unit key only when the switch is on, so with it engaged the stored row has no key and reads as grams. Plan round 2 argued the create call
could pass nothing; B-pass seat 1 (finding 1) showed that wrong once the sheet's Switch is enabled for ml: an engaged create of an ml
choice would have been SHARED as grams. The create call therefore judges the row plus the unit the user CHOSE
(`{...fields, 'weight_unit': normalizeCustomFoodUnit(servingUnit)}`) with `unitSent: unitOn`; the engaged ml create is stored as a grams row
and is not shared (pinned, mutants Y13/Y14).

### B-pass residuals (engaged switch only; `disable_custom_food_unit` is debug-set, OI-95)

- Seat 1 finding 2: an engaged-switch EDIT of a stored, already shared ml food silently withdraws it (the unit would reach the cloud as
  grams). Rollback-only path; the withdrawal is the safe direction (verified_clean in the ledger).
- Seat 1 finding 3: `SyncFlags.customFoodUnitEnabled` is read in exactly two places (the writer and the push projection), so a flip
  between a save and its push can send a unit the save did not judge. Rollback-only; the push sends the stored unit, never a guess
  (verified_clean in the ledger).

## Why the key-absent label

The deployed `get-community-review-items` selects no unit and sends no key, so until it is redeployed every item would read as grams. The
client prints "kcal per 100 g or ml" for an item with NO key and the unit only when the key is present (null from a pre-6b row is grams).
Inventing grams for a drink was the exact harm 6b named.

## Part 2b (2026-12-06, branch `ml-food-share-part2`, plan `docs/plans/food-database-weight-unit.md` section 6)

Migration 202 gave `food_database` the column; part 2b makes every reader and writer of a food row's unit ask ONE rule per side.

- **Writers and readers.** Server: `_shared/serving_unit.ts` `servingUnitOf` (ml only for the exact stored `"ml"`), used by `suggestMeal` (both handlers: the select names `weight_unit`, each pick carries `serving_unit`, one note line `ML_PICK_NOTE` when a FINAL top pick is ml), by `saved_foods.ts` `candidateFromRow` and by `promoteFoods` (an ml food's copy carries `weight_unit: "ml"`; a gram food's insert has no such key, so it is byte-identical to the pre-202 insert and a rollback of the column cannot break it). App: `isLiquidFood` and the free-pick text call `customFoodServingUnit`. One fixture, `_shared/testdata/serving_unit_fixture.json`, is read by `serving_unit_test.ts` and by `test/contracts/serving_unit_parity_test.dart`; a source pin on each side says the decision is spelled once (coach-one-rule row `tool:suggestMeal`, `pinned`).
- **Why a note and not the tool description.** The declarations are pinned byte for byte by `parity_texts_pre_3d_iii.json`; the unit travels in the data (`serving_unit`) and one `notes` line.
- **Tests and mutants.** `serving_unit_test.ts` (7, the fixture also through `candidateFromRow`), `suggestMeal_serving_unit_test.ts` (16: a select spy that fails on any `food_database` select without the `weight_unit` token, both handlers, one note for several ml picks, none for an ml row outside the top five, excluded, or on the empty answer), `promote-community-item/index_test.ts` (8), `serving_unit_parity_test.dart` (the fixture also through `freePickItem`) and `diet_serving_view_writer_to_reader_test.dart` (through `isLiquidFood`). 28 mutants (19 at build, 9 after the B-pass), each applied once with the match count confirmed, each reddened at least one test: servingUnitOf truthy; a pick dropping `serving_unit` (default and legacy); `weight_unit` dropped from each `cols` (the select spy is the only thing that sees it, `fake_sb.ts` ignores the column list); the note missing in each handler, always pushed, or computed from "any pick"; the promote insert always carrying the key, never carrying it, the raw value copied, or the ml skip back; an inline comparison in `saved_foods.ts` and in `suggestMeal.ts` (the source pin); on the app side the rule loosened to non-null or case-insensitive and an own comparison back in `isLiquidFood` and in the free-pick text.
- **Deploys.** `promote-community-item` (v24 to v25) and `ai-proxy` (v133 to v134), each its own founder go, after the merge (ledger B3b, B3c). Until `promote-community-item` is deployed the live v24 still skips an ml food (`isPromotableFood`), so no ml row can reach the library without its unit; `ai-proxy` is deployed FIRST so that, once v25 copies one, the coach already reads the unit (B-pass seat D). Nothing reaches the loop today (OI-620).
