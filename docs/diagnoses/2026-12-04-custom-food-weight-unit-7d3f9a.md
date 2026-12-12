---
bug_id: 7d3f9a
date: 2026-12-04
batch: custom-food-unit
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6b (OI-558 item 3). The custom food sheet had a fixed `g` suffix (the Weight field, the heading
  `NUTRITION FOR <DESC> · <w> g`, "Serving weight must be 1–10,000 g"), so a coffee or a juice could not be entered as
  250 ml: the user typed 250 and the app called it 250 g everywhere. A custom food had no unit anywhere (the row,
  the cloud table `user_custom_foods`, the push, the restore). The app already has a unit concept for LIBRARY rows
  (OI-517, seed v9: `weight_unit: "ml"`, absent = grams, read by `isLiquidFood`), but an own food could not carry it.
  Adding a unit also exposed: a merge-duplicates upsert updates only the columns it is sent, so an omitted `weight_unit`
  could never clear a cloud `'ml'` (an ml food edited back to g would keep the cloud ml); the share rule and the
  promotion cron would copy an ml food whose unit the review list and the promotion do not carry; and the diet chart's
  off-step fallback text ("205 g") named grams for every row.
concept: >
  Bug class 2.189: a fixed unit assumed where the data has two (a label, a suffix and a fallback string hard-coded
  to grams), and a client change that pushes a new key before its column exists (client-ahead-of-schema). Fix
  pattern in `.claude/skills/debugging/bug-classes.md`.
sot_registry_entry: >
  custom_food_mutations (6b paragraph names the three new tests; behavioral_test_path unchanged),
  and the `food_weight_unit` description extended (custom foods carry the key too); ranges recomputed by anchor.
writers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "_unit state, _UnitToggle, the Weight / Volume label and suffix, the heading, the share Switch (off and disabled for ml), the EDIT notice, _save passes servingUnit", line: 1 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "upsertCustomFood / _upsertCustomFoodLocked — every create and edit states weight_unit 'g' or 'ml' (a null servingUnit on an edit keeps the stored unit, on a create writes 'g'); the engaged switch writes no key; customFoodContentChanged and customFoodShareable decide on {...winning, ...fields}", line: 1102 }
  - { file: lib/core/services/custom_food_rules.dart, method: "kCustomFoodUnits, customFoodServingUnit, normalizeCustomFoodUnit, customFoodServingError; customFoodShareable false for ml; customFoodContentChanged compares the unit", line: 69 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomFood — weight_unit sent only when exactly 'g' or 'ml' and the switch is on", line: 456 }
  - { file: lib/core/services/sync_flags.dart, method: "customFoodUnitEnabled — opt-out switch disable_custom_food_unit (debug builds only, OI-95)", line: 178 }
  - { file: supabase/functions/promote-community-item/index.ts, method: "isPromotableFood — an ml food is not promotable", line: 141 }
  - { file: lib/features/nutrition/services/diet_plan_free_item.dart, method: "freePickItem — the off-step fallback text names ml for an ml row", line: 135 }
  - { file: supabase/migrations/200_custom_food_weight_unit.sql, method: "applied 2026-12-04 after the founder go (the draft was deleted): ADD COLUMN weight_unit text, CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml')), no default", line: 1 }
readers:
  - { file: lib/features/nutrition/providers/diet_serving_view_provider.dart, method: "isLiquidFood(foodId) via FoodRepository.getById (falls back to own foods) — UNCHANGED; the diet chart's grams view, the portion sheet and the Search rows pick an own ml food up with no change", line: 42 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "FoodLogNotifier.logFood — UNCHANGED: scaling is quantity / 100 whatever the unit (1 ml = 1 g); a LOGGED entry still reads '250g' (step 6d, OI-587)", line: 1025 }
  - { file: lib/shared/repositories/food_repository.dart, method: "_ownFoods — returns the row as stored, weight_unit included", line: 69 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_restoreCustomFoods — writes the cloud row whole, so weight_unit (ml, g or null) round-trips to a new device", line: 1 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged (custom_food_<ms> or custom_food_<cloud id>)."
sync_methods: [syncCustomItemsNow (fired after a successful write; unchanged)]
restore_methods: [_restoreCustomFoods (unchanged: writes the cloud row whole; skips a HELD id)]
cloud_table: user_custom_foods
cloud_columns: "NEW weight_unit text, nullable, no default, CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml')). Applied live 2026-12-04 after the founder's explicit go (CLAUDE.md 4.3); the client is ahead of the schema until it is applied, so the apply commit is the FIRST on the branch."
contract_test_path: test/contracts/custom_food_unit_behavioral_test.dart
related_bugs: [6a7e2c, d3b7e1, b3c7d4]
recurrence: >
  Recurrence-adjacent to 2.188 (a merge-upsert cannot clear a column it is not sent: the writer therefore always
  states the unit), 2.40 (a fabricated default persisted where another path reads it: the absent key is NOT defaulted
  to 'g' in the cloud, a legacy row stays keyless and reads as grams) and the client-ahead-of-schema class
  (`feedback_live_change_then_merge_ordering.md`, PGRST204 on a pushed key with no column). Not the same symptom as any.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  customBox is per-user (guarded box); the writer, the projection and the restore keep their existing owner checks;
  the projection is only a change of WHICH keys of the same row are sent.
provider_invalidations: "None added: the sheet reads customBox through YourFoodsSection's listener; the notifier signatures gained a servingUnit argument only."
telemetry_op_types: "none added (no new catch)."
forbidden_patterns_checked: >
  No Supabase call from a widget. No box.clear(). No new Hive box. One new Hive key on an existing row (weight_unit).
  The switch is opt-out and read in exactly two places (writer, projection; a grep test counts them). One Edge Function
  changed (promote-community-item, stricter than before; the live deploy needs its own go). One migration draft, not
  applied without the founder's go. No density conversion: 1 ml = 1 g, stored values stay per 100 of the unit.
proposed_fix: >
  The food carries a unit: local key and cloud column `weight_unit` ('g' or 'ml'), chosen in the sheet through a small
  private `G | ML` toggle on its own row (44 dp hit area, Semantics button; not WardUnitToggle, under the tap-target
  floor). Changing the unit changes labels and what is saved only: no number or field text moves. The writer ALWAYS
  states the unit on a create or an edit, so the merge-duplicates push overwrites whatever the cloud holds; a legacy
  never-edited row sends no key. Decisions (content changed, shareable) run on the row that will be written. An ml food
  is not shareable in 6b (review list and promotion do not carry the unit: step 6e). The diet chart reads the unit
  through the existing `isLiquidFood` and the off-step fallback text names ml.
regression_test_planned: >
  test/contracts/custom_food_unit_behavioral_test.dart (pure rules, writer, diet chart reads, source pins),
  test/sync/custom_food_unit_sync_test.dart (push projection, second pass after an ml-to-g edit, legacy row, stray
  strings, switch, round trip to a new device), test/widgets/custom_food_unit_sheet_test.dart (toggle, labels, error
  copy, share Switch, EDIT notice, what Save stores), supabase/functions/promote-community-item/index_test.ts (ml not
  promotable). Docker rehearsal of the migration: test/sql/custom_food_weight_unit_local.sh (21 checks; mutants: lock line moved last, CHECK NOT VALID, no
  CHECK, CHECK allows oz, DEFAULT 'g', NOT NULL; the no-NULL-arm mutant is EQUIVALENT because SQL lets NULL through a
  CHECK). MUTATION PROOF (SELF-ATTESTED; the harnesses `mutate6b_client.py` / `mutate6b_b.py` / `mutate6b_sql.py` live in the session scratchpad and are not committed): 14 client mutants in the first run, each applied once with the match count checked (13 at exactly 1; the sheet `servingUnit` call has 2 sites, so the first run mutated only the first), the file restored and verified after. 12 red, 2 survivors. Survivor 1 (the writer's share decision reading the keyless `fields` instead of the merged row) was a REAL gap: an engaged-switch edit that asks to share a stored ml food had no test; added (`an engaged edit that asks to share a STORED ml food is not shared`), then red (E=1). Survivor 2 (`customFoodContentChanged(winning, fields)` instead of the merged row) is EQUIVALENT in every reachable state: the unit differs between the stored row and the keyless fields only for a stored ml food under the engaged switch, and the share rule (`customFoodShareable(merged)`) already withdraws that row either way; the merged argument is kept so a future unit cannot reopen it. The second sheet call site (edit, not add) mutated separately: red. Promotion guard: the `weight_unit === "ml"` line removed, 2 Deno tests red. Final: 17 client mutants applied, 16 red, 1 equivalent; 1 Deno mutant red. SQL: the four draft mutants (no CHECK, CHECK allows oz, DEFAULT 'g', NOT NULL) red, the no-NULL-arm mutant equivalent (SQL lets NULL through a CHECK).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sheet, writer, rules, projection, diet fallback; the three new Dart test files green." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive tests: a create writes g or ml, an ml-to-g edit writes g, a null servingUnit on an edit keeps the stored unit, the engaged switch writes no key and keeps a stored one." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Draft rehearsed in the local docker image (supabase/postgres 17.6.1.084), 21 checks, six mutants red. Live BEFORE (2026-12-04, read-only): no weight_unit column, no check, 2 rows, one trigger (trg_suppress_redundant_updates), no column-level ACLs. Live AFTER the apply: text / nullable / no default, CHECK validated, authenticated has SELECT / INSERT / UPDATE on the column, 0 non-null rows; two B-pass seats re-read it." }
  - { tier: 5, name: migrations_applied, status: verified, evidence: "schema_migrations holds custom_food_weight_unit at version 20261204022833; backups/applied_migrations.json entry 200 carries the sha256 of the file as applied (Gate 39 pass); backups/live_schema_columns.json lists weight_unit; Gate 14 pass." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "promote-community-item isPromotableFood in the tree; Deno tests; the LIVE deploy is a separate step needing the founder's go (ledger: blocked_on_user)." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "user_custom_foods update policy is own-row with no column restriction (4a diagnose d3b7e1); a new nullable column inherits it." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "the pushed body of an ml food carries weight_unit ml, served back as the cloud row to a NEW device it restores as ml; the second pass after an ml-to-g edit carries an explicit g. That the cloud overwrites the column is PostgREST merge-duplicates behaviour the stub does not emulate: the device check is that proof." }
impact_analysis: >
  Stated limits, each with an OI row (CLAUDE.md 4.2): (1) a LOGGED ml entry still reads "250g" and does not remember
  the unit or unknown values: step 6d, OI-587 (extended to the unit). (2) An ml food cannot be shared: step 6e (review
  list, promotion, coach read the unit). (3) A saved diet plan stores its fallback text at pick time, so a later g-to-ml
  edit leaves that text stale. (4) Engaged switch: an ml food edited while the switch is engaged keeps its cloud ml
  beside a changed number (debug-only rollback). (5) The switch removal is OI-589; sharing an ml food is OI-590. (6) An APPROVED, already submitted food edited from g to ml stays approved with ml (4a's rule: an approved food keeps its status; the lock that refuses the edit is step 4c, OI-588): pinned by a test, owned by 4c. (7) With the kill switch engaged the sheet still offers ml and the choice is not saved (debug-only, OI-95). Step 7 (AI food log and Coach use
  saved values) must read the unit.
---

# A custom food or drink is measured in g or ml (programme step 6b)

## Writer / reader map

See the front matter. Before: the sheet hard-coded grams; the row, the push and the restore had no unit. After: a
food carries `weight_unit` ('g' or 'ml'); the writer states it on every create and edit; the push sends it only when
exactly 'g' or 'ml'; the restore writes the cloud row whole; the diet chart already read the key through
`isLiquidFood`.

## Why the writer always states the unit

A merge-duplicates upsert updates only the columns it is sent. If the writer omitted the key for a g food, a food
edited from ml to g would keep the cloud's old ml, and a food re-created after a cancelled delete could resurrect it.
Stating 'g' or 'ml' on every create and edit closes every such path with no extra state. The cost: the client pushes
a key the cloud must already know, so the column is applied first (the apply commit is the first on the branch, and a
push-recording test only lands after it).

## B-pass fold (platform, two seats, docs/reviews/custom-food-unit-bpass.md)

No P0 or P1. One P2 and nine P3. Folded with their own mutants: the "unreadable box means ON" test now really closes the box (mutant: the getter's catch returns false, red), and an approved, submitted g food edited to ml is pinned (mutant: the approved branch dropped, red, 3 tests). Doc wording and board dates corrected from the clock. Lesson: a test whose title claims a catch arm must reach it, and a flow pinned on its no-op arm needs its changing arm pinned too.
