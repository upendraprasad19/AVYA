---
bug_id: 6a7e2c
date: 2026-12-03
batch: custom-food-values
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6a (OI-558 item 2). Only a name and calories were required to add a custom food;
  a blank protein, carbs, fat or fiber was stored and logged as 0 (`custom_food_sheet.dart` `_save`:
  `double.tryParse(...) ?? 0`), so a food whose macros the user did not know read as "0 g" everywhere
  and the day total under-counted with nothing saying "unknown". The sheet asked for values "per 100 g",
  which reads as "per serving" (a typed 120 for a 150 g bowl was stored as 120 per 100 g). Making a blank
  UNKNOWN exposed three more things: the cloud push projection omitted a null key (`if (src[k] != null)`),
  and a PostgREST merge-duplicates upsert updates only the columns it is given, so a blank saved over a
  known value would never clear the cloud column and a restore would bring the old value back; a form that
  shows a derived per-serving number and converts back from the SHOWN text drifts the stored per-100 g value on
  every no-op save (33.37 shown as 50.1 at 150 g stores back as 33.4), which the 4a content-change rule then
  reads as an edit and withdraws a shared food from review; and the community promotion copied a
  food row without checking that it was still shared or fully known.
concept: >
  Bug class 2.188: a blank folded to 0 where "unknown" is a real value, plus an omitted key in a
  merge-upsert that cannot clear a column. Fix pattern in `.claude/skills/debugging/bug-classes.md`.
sot_registry_entry: >
  custom_food_mutations (description extended; ranges recomputed by anchor; behavioral_test_path
  unchanged, the 6a tests are named in the description).
writers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "_save + the seed / clean rule + _onWeightChanged — per-serving entry, blank = null, a clean field keeps the STORED per-100 g value", line: 474 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "upsertCustomFood / _upsertCustomFoodLocked — nullable macros stored as PRESENT null keys, serving values null, submitted_to_db = shareable && ..., the switch coercion", line: 1102 }
  - { file: lib/core/services/custom_food_rules.dart, method: "perHundredFromServing, servingTextFor, parseCustomFoodNumber, customFoodValueKnown / UnknownFields / Shareable, customFoodStdFields (nullable), customFoodContentChanged (null vs 0, nullIsZero)", line: 69 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomFood — the nine value keys go whenever the row HAS the key, a null included", line: 456 }
  - { file: lib/core/services/sync_flags.dart, method: "customFoodUnknownValuesEnabled — opt-out switch disable_custom_food_unknown_values (debug builds only, OI-95; removal OI-586)", line: 178 }
  - { file: supabase/functions/promote-community-item/index.ts, method: "isPromotableFood + promoteFoods — skips a food that is not submitted or has a null calories / protein / carbs / fat; handler exported, serve under import.meta.main", line: 131 }
readers:
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method: "Search row subtitle 'some values unknown' (own foods) + the log-tap snackbar naming the unknown values (root messenger, only for a SAVED log)", line: 223 }
  - { file: lib/features/nutrition/services/diet_plan_food_search.dart, method: "searchDietPlanFoods skips an own food with an unknown protein / carbs / fat; hiddenOwnFoodCount", line: 122 }
  - { file: lib/features/nutrition/widgets/diet_plan_food_search_sheet.dart, method: "hiddenCount line", line: 123 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "FoodLogNotifier.logFood — UNCHANGED: a null still counts as 0 in the logged entry (step 6d, OI-587)", line: 1025 }
  - { file: lib/shared/repositories/food_repository.dart, method: "_ownFoods — returns the row as stored, nulls included", line: 69 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged (custom_food_<ms> or custom_food_<cloud id>)."
sync_methods: [syncCustomItemsNow (fired after a successful write; unchanged)]
restore_methods: [_restoreCustomFoods (unchanged: writes the cloud row whole, nulls included; skips a HELD id)]
cloud_table: user_custom_foods
cloud_columns: "calories/protein/carbs/fat/fiber_per_100g and calories/protein/carbs/fat_std, all nullable numeric (verified live 2026-12-03); no schema change, no migration."
contract_test_path: test/contracts/custom_food_values_behavioral_test.dart
related_bugs: [d3b7e1, b3c7d4, a59977, e4a1b7, d8a2f6]
recurrence: >
  Recurrence-adjacent to 2.100 (an upsert body that carries NULL for a column the device does not hold: this
  is the mirror, an OMITTED key that cannot clear a value), 2.40 (a fabricated default persisted where another
  path reads it: `?? 0`), 2.185 (one writer for one row identity; same files) and `e4a1b7` / `d8a2f6` (a sparse map
  written whole deletes what it omits; `measurementMergeSafeBody`). Not the same symptom as any of them.
ist_handling: not_applicable — no date key is read or written.
cross_account_guard: >
  customBox is per-user (guarded box); the writer, the projection and the restore keep their existing owner
  checks; the projection is only a change of WHICH keys of the same row are sent.
provider_invalidations: "None added: the sheet reads customBox through YourFoodsSection's listener; the notifier signatures gained double? only."
telemetry_op_types: "none added (no new catch; `_save` has no try/catch; the writer's existing nutrition_write_service_upsert_custom_food reason covers a throw)."
forbidden_patterns_checked: >
  No Supabase call from a widget. No box.clear(). No new Hive box or key. The switch is opt-out and read in exactly
  two places (writer, projection); the old stored shape and the old body are reachable. One Edge Function changed
  (promote-community-item, stricter than before; the live deploy needs its own go and is order-independent of the
  merge). No migration, no live write.
proposed_fix: >
  Unknown is a null kept as a PRESENT key through the writer and the projection. The sheet asks for the serving first
  and the values for one serving, converts with `perHundredFromServing` (weight validated first, 4 decimals), and
  decides clean or dirty per field by a SEED text (the text the code last wrote): a clean field keeps its stored
  per-100 g value exactly, a valid weight change rewrites every seed and re-derives the clean fields from the stored
  value at ONE decimal (the input formatter cuts longer text). `submitted_to_db` needs calories, protein, carbs and fat
  known (fiber optional), except for an approved, already submitted food (4a's rule; the lock is step 4c, OI-588).
  The Search row says "some values unknown", the log tap names the unknown values, the diet chart does not offer a
  food whose protein, carbs or fat is unknown (and says how many are hidden), and the promotion guard refuses a
  withdrawn or incomplete food.
regression_test_planned: >
  test/contracts/custom_food_values_behavioral_test.dart (pure rules + writer, 21 tests),
  test/sync/custom_food_values_sync_test.dart (two-pass push body, legacy row, switch, round trip to a new device),
  test/widgets/custom_food_values_sheet_test.dart (order, placeholders, prefill, re-derive, validation, the seed rule,
  what Save stores), test/widgets/food_search_unknown_values_test.dart (Search row + the log-tap snackbar above the
  page, through showLogFoodSheet), test/nutrition/diet_plan_food_search_unknown_test.dart,
  supabase/functions/promote-community-item/index_test.ts. Existing tests repointed, never loosened:
  test/widgets/custom_food_edit_sheet_test.dart (fields by Key, per-serving numbers).
  MUTATION PROOF: 53 mutants (SELF-ATTESTED; the harness `mutate6a.py` / `mutate6a_b.py` lived in the session scratchpad and is not committed), each applied once with
  the match count checked to be exactly 1, the lib files restored and verified (grep of the unmutated lines) after.
  First run: 50 applied, 48 red, 2 survivors. R6 (a lone dot parsed as 0) is EQUIVALENT by construction: the guard
  `t.isEmpty || t == '.'` returns before the changed line, and `double.tryParse('.')` is null anyway; replaced by R6b
  (a blank parsed as 0), red. W6 (`nullIsZero` not passed to the content-change rule) survived because the engaged
  fixture coerced the value to 0 before the comparison: a REAL test gap, closed by a test where a shared food with a
  stored null fiber is saved untouched with the switch engaged (W6b, red). S11 (the serving block moved below the
  nutrition fields) had no mutant that could be written as a one-line replacement; a scripted block move (S11b) is red.
  A second gap found while writing the harness: no test covered the share guard on the EDIT path for an UNSHARED food
  with the toggle on (W4 would have survived): test added before the run, W4 red. Covered: pure rules (R1 to R16),
  writer (W1 to W6), projection (P1 to P3), switch (F1, F2), sheet state machine (S1 to S11), Search row and log tap
  (V1 to V4), diet chart (D1 to D5), promotion guard (E1 to E4). The "capture the messenger before the await" rule
  has no behavioral mutant (the await is on a real write inside runAsync); `use_build_context_synchronously` in the
  whole-project analyze is its guard, stated plainly.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sheet, writer, rules, projection, readers; whole-project flutter analyze --no-fatal-infos clean; the six new test files and the repointed ones green." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive tests: a null stored as a present key with null serving values, the edit overwrites a known value with null, a known 0 stays 0." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Live 2026-12-03 (MCP execute_sql, project dedsavbjuwgarrhphgnl): calories/protein/carbs/fat/fiber_per_100g and the four *_std columns are nullable numeric, no check constraints, only the pkey and the users FK; one trigger trg_suppress_redundant_updates (drops byte-identical updates, so null over null is harmless)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03: 2 rows, 0 approved, none with a null protein." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "promote-community-item guard in the tree; deno check --node-modules-dir=none passes; 3 Deno tests. The LIVE deploy is a separate step needing the founder's go (ledger: blocked_on_user). CORRECTED by the B-pass: the live trigger trg_auto_approve_community (AFTER INSERT on community_reviews) sets approved = true on the 10th approve vote with NO submitted_to_db / null check (pg_trigger + pg_get_functiondef, 2026-12-04), so the cron guard is reachable only for a row the trigger did not flip. The trigger guard is a catastrophic-tier migration that needs the founder go: step 4c, OI-588." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "user_custom_foods update policy is own-row with no column restriction (4a diagnose d3b7e1): a client can already PATCH its own row; unchanged by 6a." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "the second push after blanking a known value carries the key with a null (stub server body), and that body served back to a NEW device restores the null; the cloud clearing a column on a null is PostgREST merge-duplicates behaviour the stub does not emulate: the device check is that proof." }
impact_analysis: >
  Stated limits, each with an OI row (CLAUDE.md 4.2): (1) a LOGGED entry still counts an unknown as 0 and does not
  remember it: step 6d, OI-587 (6a warns at the log tap and hides the food from the diet chart; decision 1 reaches the
  logged entry only in 6d). (2) A community-approved food is not locked (founder decision 4; 4a built "stays approved,
  still editable"): step 4c, OI-588. (3) A second device that already holds a value never learns a clear: the restore
  skips a held id (pre-existing last-write-wins for numbers; stated, not changed; proven for a NEW device only).
  (4) Votes persist across content edits (pre-existing, 4a). (5) A restored row with a per-100 g null and a serving
  number is a shape no writer in this app produces; an untouched save of it would null the serving value (unreachable,
  verified_clean). (6) The switch removal is OI-586. (7) The live trigger `trg_auto_approve_community` approves a withdrawn or blanked food on its 10th vote with no guard (B-pass seat B, verified live): step 4c / OI-588 adds the guard to the trigger (a migration, the founder's go to apply); 6a's client rule (`customFoodShareable`) and the cron guard do not cover that path. The live deploy of promote-community-item needs the founder's go.
  Device check added to the programme's end list: a food with a blank protein reads unknown in the sheet and Search,
  the log tap names it, it is still unknown after a restore on a NEW device, and blanking a known value reads null in
  the cloud column.
---

# Custom food values per serving, and unknown values (programme step 6a)

## Writer / reader map

See the front matter. Before: a blank macro was stored as 0 and read as 0 by every reader; the push omitted a null.
After: unknown is a present null through the writer, the push, the restore and the readers that must care (the Search
row, the diet chart, the log tap, the promotion guard); the logged entry is step 6d.

## Why a seed text, not a dirty flag

The sheet shows a derived number (the value for one serving) and the user may change either the weight or a value.
A sticky "was edited" flag makes a no-op touch (type a character, delete it) convert the SHOWN one-decimal text back
and change the stored density (12.3 per 100 g at 30 g shown as 3.7 stores back as 12.33), which the 4a content-change
rule reads as an edit, so a shared food was withdrawn from review by a no-op. A seed text (the text the code last wrote)
makes a field clean exactly when it shows what Save will store; a weight change rewrites every seed, so a value typed
back to an OLD seed after a weight change is correctly dirty. Seeds are at most one decimal because the input
formatter (`^\d*\.?\d{0,1}`) cuts longer text on every edit: a seed with three decimals could never be retyped (found by
plan review round 3; the first draft of the plan had three).

## What the first mutation run found

W6 survived: the engaged-switch fixture coerced the unknown to 0 before the comparison, so whether `nullIsZero` was passed
could not matter. The case that needs it is a restored row whose stored fiber is null (the coerced 0 against the stored
null): added as a test. The same review found that the share guard on the edit path of an UNSHARED food had no test.

## B-pass fold (platform, two seats, docs/reviews/custom-food-values-bpass.md)

No P0. Defects folded with their own mutants (A1 numeric String known, A2/A3 hidden count ignored excludeIds: all red, `mutate6a_c.py`). One ground-truth sentence of the plan and of this doc was FALSE and is corrected above: the live trigger `trg_auto_approve_community` approves a food on its 10th vote with no guard, so the cron guard is reachable only for a row the trigger did not flip; the trigger guard is step 4c (OI-588), a migration needing the founder go. Lesson: a negative live claim is checked by joining `pg_trigger` to `pg_proc` on the FUNCTION name.
