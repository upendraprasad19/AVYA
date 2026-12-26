# Plan: custom food values per serving, and unknown values (programme step 6a)

Programme: `docs/plans/2026-12-01-signout-foodlog-followups.md`, step 6. Closes OI-558 item 2 for the food's own surfaces and builds the "per serving" half
of founder decision 2. Tier: platform (`scripts/blast_radius_from_diff.dart` over the planned paths printed `platform`, 2026-12-03). Status: v4 (round 1:
two seats, 20 findings; round 2: two seats, 22 findings, no P0; round 3: two seats, 5 P1 (mechanical), no P0; all folded below; round 3 was mechanical-only). Execution mode: inline, one worktree (`custom-food-values`).

## 0. Why step 6 is split (CLAUDE.md 4.12.1)

| Unit | Work | Schema | Tier |
|---|---|---|---|
| **6a (this plan)** | The sheet takes the serving weight FIRST and the nutrition FOR THAT SERVING; a blank value is stored and synced as unknown (null) and shown as unknown; logging such a food says so; the community promotion refuses an unknown | none (cloud columns nullable, verified live 2026-12-03) | platform |
| 6b | A food or drink is measured in g or ml (one nullable column; the live apply needs the founder's own go) | one column | platform |
| 6c | "Estimate with AI" fills blanks from name + serving, editable, one AI text log unit | none, client only | account |
| 6d (OI-587) | A logged entry remembers which values were unknown and shows them as unknown | none | platform |
| 4c (OI-588) | Lock a community-approved food (founder decision 4; 4a built "stays approved, still editable") | none | platform |

6d and 4c are numbered programme rows with an OI and their own plan, NOT parked questions. 6a does NOT satisfy decision 1 for a logged entry (6d does) and
does NOT lock an approved food (4c does); the diagnose, the B-pass file and the report say so. Closure ledger (4.2): `docs/audit/2026-12-03_custom_food_values.closure.yaml`.

## 1. Bug history (CLAUDE.md 4.1.5)

`docs/diagnoses/INDEX.md` for custom food: `d3b7e1` (4a), `b3c7d4` (4b), `a59977`, `ac8d4a`, `c7e2a9`: none concerns null values. Recurrence class for the
projection: `e4a1b7` / `d8a2f6` (a sparse map written as a whole value deletes what it omits) and `measurementMergeSafeBody` (an absent key leaves the cloud
value alone, a null clears it): cited in the diagnose `recurrence:`. Value-semantics grep over `test/` and `supabase/functions/` (`fiber_per_100g`, `protein_std`,
`calories_std`, `showCustomFoodSheet`, `addCustomFood(`, `editCustomFood(`, `upsertCustomFood(`, `customFoodValidationError`, `customFoodStdFields`):
tests repointed, never loosened: `custom_food_edit_sheet_test` (indexes fields with `find.byType(TextField).at(1|6|7)`: prefill `55` becomes 110, typing 60 stores 30; fields get Keys), `custom_food_delete_sheet_test`, `custom_food_edit_behavioral_test` (an omitted fiber is the stored 0:
the writer's `fiberPer100g` default stays `0` for non-sheet callers), `custom_food_mutations_writer_to_reader_test`, `food_search_own_foods_writer_to_reader_test`,
`diet_plan_food_search_test`, `diet_plan_food_search_restored_custom_test` (a restored food with per-100 g macros and no std keys must stay offered), and
`nutrition_redesign_sync_test` (it slices the source at `addCustomFood(` / `upsertCustomFood(` plus 2500 chars: measure the offset after the change, never widen the
pin). Server readers: `get-community-review-items` and `promote-community-item` (W4), `restore-user-snapshot` (`select *`, nulls verbatim), `delete-account` (deletes
only); `suggestMeal.ts` reads the LIBRARY, not own foods.

## 2. Writer and reader map (read at `ab4996954`; lines re-read by two review rounds)

Writer: `NutritionWriteService.upsertCustomFood` (`nutrition_write_service.dart:1102`) -> `_upsertCustomFoodLocked` (`:1143`; `fields` at `:1183-1195`; the edit row is
`{...winning, ...fields}` with `updated_at` at `:1275-1291`); std from `customFoodStdFields` (`custom_food_rules.dart:77`, `Map<String, num>`); UI callers only through
`CustomFoodNotifier.addCustomFood` / `editCustomFood` (`nutrition_provider.dart:1302-1345`) from `custom_food_sheet.dart` `_save` (`:341`).

| Reader | file:line | a null today |
|---|---|---|
| Search tab row | `search_mode_body.dart:211-218` | `calories_std ?? calories_per_100g ?? 0` |
| Search tap logs | `search_mode_body.dart:239-251` -> `logFood` (`nutrition_provider.dart:1036-1058`) | null counts 0 in the entry total |
| Diet chart own-food search | `diet_plan_food_search.dart` `ownById` loop, `diet_plan_free_item.dart:92,136-146` (`macro()`: per-100 g if a num, else std if a num, else 0), `diet_plan_food_search_sheet.dart:62,146` | unknown reads as 0 |
| `customFoodContentChanged` | `custom_food_rules.dart:95-119` | `_n(null)` = 0; a stored serving weight of 0 reads as changed |
| Cloud push | `sync_community.dart:456-496` `_projectCustomFood`; `_syncCustomItemsPass` `:241-262` (single `upsert(onConflict: 'id')`) | null key omitted: the cloud value stays |
| Cloud restore | `sync_community.dart:581-648` (`:645-646` writes the row whole; a HELD id is skipped) | keeps nulls |
| Review list / promotion | `get-community-review-items/index.ts:73-79` (`submitted_to_db = true AND approved = false`), `promote-community-item/index.ts:128-155` (`select *` by id, inserts into `food_database`, whose macro columns are nullable) | copies as stored; does not recheck `submitted_to_db` |
| Submissions screen / chip | `submissions_screen.dart:467` (`?`), `your_foods_section.dart:116-124` | fine |

Live (MCP, 2026-12-03): the nine value columns, `standard_serving_g`, `standard_serving_desc` nullable; only the pkey and the `users` FK; one trigger
`trg_suppress_redundant_updates` (drops byte-identical updates); 2 rows, 0 approved, none null. `SyncFingerprint` keeps null keys (`sync_skip_index.dart:123-134`): a known
-> null edit re-pushes; existing rows have no nulls, so no re-push storm. No `fiber_std` column.

## 3. Design

**Storage stays per 100 g** (cloud schema, `FoodRepository`, `logFood` scaling, diet chart, community copy all read per-100 g keys). The SHEET converts. Copy and the
conversion parameter are unit-neutral (`servingAmount`) so 6b adds ml without rewriting them; the label reads "100 g" now.

**W0 pure rules (`custom_food_rules.dart`).**
- Parse: `text.trim()` empty or `'.'` is unknown (null); `'0'` / `'0.0'` is a KNOWN zero; `'5.'` is 5.
- `perHundredFromServing(double? typed, double servingAmount)`: null stays null; it THROWS `ArgumentError` for a non-finite or above-100000 typed value or a weight that is not finite in 1 to 10000
  (a pasted 310-digit number is `Infinity`); the sheet validates both BEFORE calling, so it never throws in the app; result `typed * 100 / servingAmount` rounded with `roundToDouble`
  to 4 decimals.
- `servingTextFor(double? per100, double servingAmount)`: `per100 * servingAmount / 100` rounded to ONE decimal (the input formatter `^\d*\.?\d{0,1}` at `custom_food_sheet.dart:557` cuts anything longer on
  every edit, so a seed with more decimals could never be retyped), trailing `.0` dropped, never `toString()` of the raw double; null -> ''. A clean field never converts from its text, so the
  1-decimal display costs nothing in the stored value; `_isValid` and the calories rule read the EFFECTIVE per-100 g value (the stored one while clean), because a tiny value displays as `0`.
- `customFoodValueKnown(row, key)`: the per-100 g value is a num, or the std value is a num (exactly `freePickItem.macro()`'s test, `diet_plan_free_item.dart:136-146`); a String that parses counts, an empty String does not.
- `customFoodShareable(row)`: calories, protein, carbs and fat known; FIBER IS OPTIONAL (most people skip it; a library copy with an unknown fiber reads as unknown).
- `customFoodUnknownFields(row)`: the names of protein / carbs / fat that are not known (fiber is not listed): the ONE source of R1, R2 and R3. The shape (per-100 g null, std a number) is
  produced by no writer in this app (the old writer always wrote both), so the untouched-save nulling of such a std is unreachable; stated, not handled.
- W3: `customFoodContentChanged(old, next, {nullIsZero})` compares null against a number as CHANGED (both null equal) unless `nullIsZero` (the writer passes the engaged switch, so
  the engaged withdrawal decision is the old one); a stored serving weight `<= 0` reads as 100 like null.
- `customFoodStdFields` takes nullable macros, returns `Map<String, num?>` with ALL four keys (null for an unknown); known values keep the whole-number rounding (a known 0.4 g
  protein is `protein_std` 0 as today; stated, not changed).

**Sheet state (the dirty rule, round 2).** Each of the five number fields has a SEED TEXT: the text last written into it by the code (the prefill, or a re-derive). A field is
CLEAN iff its current text equals its seed text (not a sticky onChanged flag): typing and deleting, or retyping the same text, leaves it clean (seeds are at most 1 decimal, so the formatter
can reproduce them; a test sets one through the real formatter). Save: a clean field keeps its
STORED per-100 g value (null stays null; create mode has no stored value, so every non-blank field is converted); a dirty field is converted from its text. When the weight text
changes to a VALID weight, the seed of ALL five fields is rewritten to `servingTextFor(stored per-100 g, new weight)` and the TEXT is rewritten only for fields that were clean (a programmatic
`controller.text =` does not fire `onChanged`); a dirty field whose text is later typed back to the new seed is then clean exactly when the screen shows what Save keeps; while the weight is blank or invalid nothing is re-derived and nothing divides. A dirty field keeps its typed number as "per the new serving" and is
converted with the new weight (pinned; the helper line says the numbers are for one serving). Calories obeys the same rule. So an untouched save and a description-only or
weight-only edit never drift a stored density, and a shared food is not withdrawn by a no-op.

**W1 (writer).** `upsertCustomFood` and the notifier take `double?` for protein, carbs, fat, fiber (default `0` for non-sheet callers); calories required. A null is stored under its key.
The notifier's protein, carbs and fat become `required double?` (an omitted one cannot silently store unknown) and only fiber keeps `double? = 0`.
`submitted_to_db` on CREATE = `shareable && toggle`; on EDIT, with `base = submittedAfterEdit(...)`: `(approved && wasSubmitted) ? base : shareable && base` (an approved, already submitted
row keeps 4a's rule and 4c owns the lock; any other row with an unknown is never submitted: a shared food blanked is withdrawn, an untouched save of a shared row that already holds a stored
null is withdrawn too, intended). Engaged switch: a null macro is coerced to 0 BEFORE `customFoodStdFields` and the shareable check (the old stored shape). Edit still stamps `updated_at`.

**W2 (projection).** `_projectCustomFood` sends the five per-100 g keys and the four std keys whenever the row HAS the key (`containsKey`), null included; a legacy row lacking a key
still omits it. Limit stated plainly: the restore skips a HELD id, so a second device that already holds a value never learns a clear; the push-to-restore round trip is proven for a new
device only. The cloud clearing a column on a null is PostgREST merge-duplicates behaviour the stub server does not emulate: the DEVICE check is that proof.

**W4 (server, defence in depth).** `promote-community-item` `promoteFoods`: after loading `source`, `continue` unless `source.submitted_to_db === true` and calories, protein, carbs,
fat are all non-null (a withdrawn-and-blanked food can still get its last vote from a stale review list; the cron would copy nulls into the library and mark the row approved); the response body
gains a `foods_skipped` count, no per-tick log line. CORRECTED by the B-pass (seat B, re-verified live 2026-12-04 with `pg_trigger` joined to `pg_proc`): the trigger `trg_auto_approve_community` (AFTER INSERT on `community_reviews`) IS enabled and sets `user_custom_foods.approved = true` on the 10th approve vote with no `submitted_to_db` or null check, so the cron's `source.approved === true` skip normally fires first and this guard covers only a row that reached 10 votes without the trigger flipping it. The same guard in the trigger is a migration on a SECURITY DEFINER function (catastrophic tier, needs the founder's go to apply): it ships with step 4c (OI-588), the step that owns the approval state. (The earlier text of this paragraph said no trigger used the function: false.) Buildability: `promoteFoods` is exported and `serve` moves under
`if (import.meta.main)` (the `revenuecat-reconcile` pattern); `promoteFoods` and `countApproveVotes` stay in `index.ts` (a Dart pin matches `await countApproveVotes(admin, "food")`);
`deno check --node-modules-dir=none supabase/functions/promote-community-item/index.ts` runs before the commit. A function deploy needs its own go (CLAUDE.md 4.3); the guard is stricter than
today, so merge and deploy are order-independent.

**Kill switch (4.6).** ONE switch `disable_custom_food_unknown_values` (`SyncFlags.customFoodUnknownValuesEnabled`, opt-out, unreadable box = ON, debug-set only per OI-95, field
rollback = revert of the merge; removal OI-586). Read in exactly TWO places: the writer and the projection. NOT in the sheet or W4. "Engaged = the old row and body" holds for the same
TYPED per-100 g values (weight 100), never at sheet level; every record says so.

**R1 (search row).** A food with `customFoodUnknownFields` non-empty adds " . some values unknown" (own foods only: `FoodRepository.isOwnFoodResult`). **R2 (diet chart).** In `searchDietPlanFoods`' `ownById` loop an own
food whose protein, carbs or fat is unknown by `macro()`'s own test (per-100 g not a num AND std not a num) is not offered; a separate pure `hiddenOwnFoodCount(customFoods)` (newest
row per id, regardless of the query; it and the `ownById` loop share one newest-per-id helper so the empty-name and `excludeIds` rules cannot drift) feeds a new `hiddenCount` parameter of `DietPlanFoodSearchSheet` / `showDietPlanFoodSearchSheet`, which shows "N of your foods are hidden because some
values are unknown" while N > 0, also with an empty query; `searchDietPlanFoods`' return type is unchanged. **R3 (log tap).** In `SearchModeBody` the root `ScaffoldMessenger` is captured
BEFORE the awaits; the `SingleFlight.run` closure returns `logFood`'s record (today it returns `true` and discards it, so `ran != null` is no success signal); when `ran?.success == true`
and the item is an own food with unknown fields, the snackbar "Protein and fat are unknown for X and count as 0." is shown
just before `onLogged()` (the Log sheet pops there, so the root messenger shows it above the page); fiber never triggers it.

**Sheet layout and copy.** Order: STANDARD SERVING (description, weight in g) first, then "NUTRITION FOR <description> · <weight> g" (a blank description reads "1 serving", long text
ellipsizes) with Calories *, Protein, Carbs, Fat, Fiber; the protein, carbs and fat placeholders read "unknown", fiber's reads "optional" (`0` is never a placeholder; calories keeps `0`); helper line: "Leave a value blank if you
do not know it. It shows as unknown and counts as 0 in your day. Fiber is optional." The share toggle is hidden while calories, protein, carbs or fat is blank and one hint line shows in its place
("Add protein, carbs and fat to share this food"). The weight is validated first (blank, 0, under 1, over 10,000, not finite: the existing weight message, nothing converted); then the per-100 g
values are range checked (`customFoodValidationError` takes nullable macros and skips nulls); error copy is neutral ("Check the number and the weight for <field>."). `_isValid` keeps `calories > 0` on
the typed number. A stored weight of null or 0 prefills 100. The review notice already shows for a submitted, unapproved food.

## 4. Tests (each fails without its part; each mutated once, 4.4 rule 21; every conversion fixture uses a weight other than 100: 30, 150, 250)

- `test/contracts/custom_food_values_behavioral_test.dart` (writer + pure rules): null stored with the key present, std keys present and null (mutants: coerce to 0; `.round()` of null);
  known 0 stays 0; create/edit x shared/not x approved/not x known/unknown/blanked truth table (W1); `customFoodContentChanged` 0 <-> null and weight 0 (mutant: restore `_n`);
  `perHundredFromServing` (150 g, typed 50.1 -> 33.4; mutants: `x*w/100`, convert from rounded text, no rounding, `round()` instead of `roundToDouble`), `servingTextFor` (1 decimal, idempotent), the
  non-finite / huge typed value and a bad weight throw `ArgumentError`; `customFoodContentChanged` with and without `nullIsZero`; engaged switch = old row for weight-100 input; unreadable box = ON.
- `test/sync/custom_food_values_sync_test.dart` (stub server): TWO passes: push with protein 5, clear the server log, edit to null through the writer, `foodWrites().last` after
  `pumpEventQueue`, assert `containsKey('protein_per_100g')` AND null (mutants: back to `!= null`; the fingerprint strips nulls so nothing is sent); a legacy row lacking the key stays absent
  (mutant: send every key); restore round trip: the captured body is served back as the cloud row to a NEW box, restored, key present and null; engaged switch = the old body.
- `test/widgets/custom_food_values_sheet_test.dart` (keys on fields; `enterText` fires onChanged): order by `getTopLeft`, placeholders, a blank saves null, typed 150 g values store per-100 g,
  weight 0 / blank / 20000 saves nothing and shows the weight message (no NaN), the untouched save of a seeded shared food (`submitted_to_db: true`, `approved: false`, per-100 g 33.37 at 150 g
  and a legacy 12.3 at 30 g and 7 g) keeps the per-100 g values, the std fields and `submitted_to_db`, and the push payload minus `updated_at` unchanged; type-and-delete and clear-and-retype stay clean; a
  weight-only edit keeps the density (clean fields re-derive, calories too); a dirty field reverted to its OLD seed after a weight change stays dirty (the screen is what Save keeps); a seed with
  one decimal retyped through the real formatter stays clean; a dirty field plus a weight change converts with the new weight; while the weight is invalid nothing is re-derived; a description-only
  edit keeps the stored values incl. null; `.` is blank, `0` is known; share toggle hidden while blank + hint; the new weight message and range copy.
- `test/widgets/food_search_unknown_values_test.dart` (R1; R3 through `showLogFoodSheet` opened from a Scaffold page (mounting `LogFoodSheet` alone cannot prove the pop): the snackbar is on screen after the sheet pops, names the right fields, not on a library row, not on fiber, not
  on a failed log (a fake `foodLogProvider` notifier), not on a second tap (the flight key pre-occupied via `searchTapFlightKey`), not on a library row; the "capture before the await" rule is
  guarded by `use_build_context_synchronously` in the whole-project analyze, said plainly), `test/nutrition/diet_plan_food_search_unknown_test.dart` (R2; fixture distinguishes `protein_std: null` from 0 and a restored row with per-100 g and no std;
  mutants: either-null hides, std-only check, fiber hides; the hidden line with an empty query; a pin that `diet_plan_screen_swap.dart` passes `hiddenOwnFoodCount(custom)` to the sheet, presence only).
- `supabase/functions/promote-community-item/index_test.ts` (W4; a chain-builder fake with `from().select().eq().eq().maybeSingle()`, `insert`, `update().eq()` and the paged vote read): a source with `submitted_to_db` false, or a null macro, is not inserted and not marked approved; a complete shared one is (mutants: drop either guard).
- Wiring pins presence only. SoT concept `custom_food_mutations` (`docs/sot_registry.yaml:2979`; its `behavioral_test_path` stays `custom_food_edit_behavioral_test.dart`, the new writer test is added to its tests;
  ranges for it, `custom_food_delete` (`:3149`) and `food_search_own_foods` recomputed by anchor from the merge base).

## 5. Records, gates, device check

- Diagnose (`touched_layers_checked`: 1 client, 2 Hive, 3 schema, 4 data, 6 EF code vs deploy, 8 RLS (own-row update), 12 client -> server -> restore round trip; `recurrence:` e4a1b7, d8a2f6; mutations
  with counts; two-device last-write-wins and the held-id limit stated); debugging bug class 2.188; nested `lib/features/nutrition/CLAUDE.md` and `lib/core/services/CLAUDE.md` rows; `docs/naming_conventions.md`
  (switch, `customFoodShareable`, `perHundredFromServing`, `servingTextFor`, `customFoodUnknownFields`, "unknown value"); OI-558 item 2 note; plan-review record `docs/plan-reviews/custom-food-values.md` (`plan`, `blast_radius: platform`, `review_rounds: 3`, `mechanical_only: true`, `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted`, `bpass_review`; prose: not ship-dark, default ON); B-pass file
  `docs/reviews/custom-food-values-bpass.md` with its `## Tuning entry`; the closure ledger with a findings list (a `blocked_on_user` entry for the W4 deploy go, entries for the device checks, `verified_clean` for the pre-existing votes-persist-across-edits note and the unreachable std-only shape; OI-587 and OI-588 are their own rows); the diagnose id is grepped for a collision first and the commit carries `closes-diagnose:`; the retrospective memory; `check_context_artifact_budget --record`.
- Gate loop: whole-project `flutter analyze --no-fatal-infos`, pre-commit gates, `land_pr.sh <pr> --ci-only`, B-pass (platform), merge via `land_pr.sh`. Gate 15 / token-watch ledger: not triggered; a new catch uses `recordNonFatal`.
- Deploy: `promote-community-item` (W4) needs the founder's own go; it is independent of the merge.
- Device check (programme list): a food with a blank protein reads "unknown" in the sheet and Search, the log tap names it; on a NEW device after restore it is still unknown; blank a known value and the cloud
  column reads null (the proof the stub cannot give).
