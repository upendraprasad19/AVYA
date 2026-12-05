---
bug_id: d6e1a9
date: 2026-12-05
batch: custom-food-logged-values
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6d-i (OI-587, founder decision 1 of 2026-12-01: "a blank value is shown as unknown, never
  as zero"). Step 6a made a custom food's blank protein, carbs or fat UNKNOWN on the food's own surfaces, but
  `FoodLogNotifier.logFood` still counted it as 0 in the logged entry and the entry did not remember it:
  the Edit Macros sheet showed a plain 0 for a value nobody knew, and a Save that touched only calories
  rewrote every other total from the sheet's rounded prefill (a stored 12.6 shown as 12 saved back as 12).
  The marker cannot live in the values: `clampMealPayloadValues` rewrites null and non-number values of the
  five numeric keys to 0.0, and every whole-row copier (`FoodItem.fromMap`, `relogItem`, `splitMealRows`,
  the append and edit paths) rebuilds items field by field, so a new key survives only where each copier
  names it.
concept: >
  Bug class 2.190: a marker stored where a sanitiser or a field-by-field copier drops it, and a prefill
  rewritten as if the user had typed it. Fix pattern in `.claude/skills/debugging/bug-classes.md`.
sot_registry_entry: nutrition_logged_unknown
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "logMeal — sets unknown_fields from the items (entryUnknownOf); the engaged switch strips the item key and writes none", line: 90 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "appendItemsToMeal / editLog(items:) — union with the held entry key", line: 309 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "editLog + moveMealLog (retag and same-slot routes) + _applyStatedFields — statedFields clear the ENTRY key only; unknown_fields is protected, macroUpdates stripped", line: 372 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "splitMealRows — each row gets the union of ITS items, a stale source key removed", line: 1787 }
  - { file: lib/core/services/nutrition_write_source.dart, method: "FoodItem.unknown / toMap / fromMap", line: 34 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "logFood (own foods: unknownOfCustomFoodRow) + updateFoodLog (null = omit a total, statedFields)", line: 1026 }
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method: "relogItem — copies the stored item's unknown", line: 389 }
  - { file: lib/core/services/logged_unknown_rules.dart, method: "the pure rules: normalizeUnknownFields, unionUnknown, entryUnknownOf, unknownOfCustomFoodRow, withEntryUnknown, typedFields", line: 1 }
readers:
  - { file: lib/features/nutrition/widgets/edit_macros_sheet.dart, method: "editMacrosInitialText / editMacrosSavePlan / EditMacrosSheet — prefill, caption, hint, omit-untouched, owner guard (the sheet, extracted from nutrition_screen.dart)", line: 38 }
  - { file: lib/core/services/nutrition_write_source.dart, method: "FoodItem.fromMap — every copier that rebuilds items", line: 79 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged (nlog_<IST date>_<slot>_<8 hex>[_n])."
sync_methods: [nutrition_slot_put via the slot sync (the RPC stores entries verbatim, but NslotEngine.buildPayload sends a fixed key set, so the key is not sent until 6d-ii)]
restore_methods: [toLocalEntries / _localItem (rebuild without the key, 6d-ii); _restoreNutritionLogsLegacy via nutritionMergedSlotRow (derives the entry key from the union items, kill-switch path)]
cloud_table: nutrition_slot_entries / nutrition_log_items
cloud_columns: "none added: `nutrition_slot_put` stores p_entries verbatim (migration 181), so no migration and no live write in this step."
contract_test_path: test/contracts/logged_unknown_behavioral_test.dart
related_bugs: [6a7e2c, 5b2d71, a6c4e2, a3f6c9]
recurrence: >
  Recurrence-adjacent to 2.188 (the same value, one layer down), 2.187 (a claim on one writer must be mirrored
  on every writer: here the marker on every copier) and 2.40 (a fabricated default persisted where another path
  reads it: the 0 of an unknown). Not the same symptom as any of them.
ist_handling: not_applicable — no date key is read or written (the split keeps its stored IST date string).
cross_account_guard: >
  The Edit Macros sheet captures HiveUserSession.currentOwnerHash at open and refuses a Save after an account
  change (the Move sheet's moveMealOwnerChanged rule); pinned by a test that gives the OTHER account's box a row
  with the same key, so an unguarded Save would visibly write it.
provider_invalidations: "None added: the writers keep their existing onStateChanged / invalidate calls; updateFoodLog's signature gained nullable totals and statedFields."
telemetry_op_types: "event edit_macros_owner_changed (ErrorTelemetry.logEvent, no catch added)."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget (the sheet goes through FoodLogNotifier / NutritionWriteService). No box.clear().
  No new Hive box or key. The switch is opt-out, read in exactly one place, and the old row shape is reachable.
  No migration, no Edge Function change, no live write. The logged totals are unchanged (an unknown still counts 0).
proposed_fix: >
  The marker is two lists (`unknown_fields` on the entry, `unknown` on each item), present only when non-empty,
  set by ONE function and removed (never left stale) by ONE function; every copier names it; the sheet decides what
  the user STATED by comparing each field's text to its prefilled text, omits an untouched unknown field, and a typed
  value (0 included) clears only the ENTRY key; a caller's updates map can never forge it. The sheet moved to its own
  file so it can be pumped in a test.
regression_test_planned: >
  test/contracts/logged_unknown_behavioral_test.dart (28 tests, real Hive: own-food log, delete then UNDO, template and
  relog, split both ways, append and edit union, the three Edit Macros routes incl. a forged key through macroUpdates,
  the switch and its polarity, the engaged relog, carbs and fat omitted, the items-then-stated order, the legacy merged row),
  test/contracts/logged_unknown_rules_test.dart (10), test/widgets/edit_macros_unknown_test.dart (3 pure + the sheet with
  real Hive: prefill, caption, hint, untouched save, typed save, typed 0, both Save routes, a cleared field and an identical
  retype, the owner refusal with its message, the hint's rendered width, 320 and 360 px).
  MUTATION PROOF (SELF-ATTESTED; the harness `mutate_6di.py` lived in the session scratchpad and is not committed): 51
  mutants (39 first, 12 for the B-pass findings), each applied once with the match count checked to be exactly 1 and the files restored and hash-verified
  after (`RESTORED OK`). First run: 37 red, 2 survivors, both REAL test gaps, closed before the proof was believed.
  B19 (`moveMealLog`'s macroUpdates may forge `unknown_fields`) survived because the forgery test only went through
  `editLog`: a test through the retag route added, red. W7 (the owner guard removed) survived because the other
  account's box held no row with the key, so an unguarded Save wrote nothing visible: the fixture now seeds the same
  key there, red. Rules R1-R11 (alphabetical not canonical, no vocabulary filter, a string read as a list, union not
  canonical, a non-map item throws, only present nulls, fiber listed, stale key left, garbage / unchanged / typed-0
  mishandled), writers B1-B20 (fromMap, toMap, relogItem, logFood, logMeal, the switch read nowhere / leaving the item
  key, split union / stale key / wrong source, append and editLog overwriting, updateFoodLog always sending, each of the
  three routes ignoring statedFields, a same-slot route needing a macro map, stated also clearing item keys, the forged
  key through macroUpdates and through editLog), sheet W1-W9 (blank prefill for a mixed meal, blank prefill missing,
  an unknown field always sent, caption missing and pronoun, hint missing, owner guard, chips back in one Row, stated
  not passed to the writer). B-pass folds, 12 more (all red): updateFoodLog always sending carbs or fat (B21, B22), editLog
  applying the stated fields before the items union (B23), the switch getter's catch answering OFF (B24), the legacy merged
  row without its derived entry key (F1), a silent owner refusal (F2), the retag route dropping `statedFields` or sending
  an untouched protein, carbs or fat as 0 (W10-W13), five fields back in one row (W14) and the field padding back to 10 px
  (W15). Existing tests that must stay green ran as one batch (27 files plus the three new ones and three source-grep
  pins that read `sync_nutrition.dart`, all pass).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "logger, copiers, sheet, rules; the new test files and the 27 existing nutrition / slot-sync / sheet files green; whole-project flutter analyze --no-fatal-infos is the CI gate." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive tests: the marker is written only when non-empty, survives delete + UNDO, a template relog and a split, is unioned on append and edit, and a typed field clears only the entry key." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "nutrition_slot_put stores p_entries verbatim (migration 181 lines 292 and 307) and validates only keys id k s la ca src t n; nutrition_log_items has fixed columns and no unit column. No schema change is needed for the marker." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the signature nslotCanonicalText ignores extra keys, so the marker does not change a slot's fingerprint; the carry (toLocalEntries, the signature, the fake server's shallow copy) is step 6d-ii with its own plan section." }
impact_analysis: >
  Stated limits, each with an OI row (CLAUDE.md 4.2): (1) the slot sync carries the key in NEITHER direction:
  `NslotEngine.buildPayload` builds each entry and item from a fixed key set (the RPC would store a new key, migration 181)
  and `_localItem` / `toLocalEntries` rebuild without it, so a second device never sees the marker: step 6d-ii changes both
  directions and the signature (OI-587 stays open). (2) The coach `meals_today` and the manual do not say a number leaves an unknown value
  out: step 6d-iii (an `ai-proxy` deploy needs the founder's go). (3) The unit is NOT remembered by the logged entry: no
  screen prints a stored item's unit, so step 7 must read AND write it where its reader exists. (4) Stating a total
  clears only the entry key; the items keep theirs (conservative, the per-food split of a stated total is unknowable).
  (5) The switch removal is OI-617. (6) Two defects found by the first widget tests that pumped this sheet, fixed in this
  batch: the four meal-slot chips were one `Row` and overflowed at 320 and 360 px (51 px at 360): now a `Wrap`; and five
  fields in one row cut the hint "unknown" (the only sign in a blank unknown field): DM Sans 12 px is 50.4 px (4.201 em, measured
  from the font file), about 40 px was left at 360 px, so the fields are two rows (3 + 2) with 6 px side padding.
  (7) A cleared unknown field and a retyped IDENTICAL text are no statement (the old sheet turned a blank into 0): the
  recorded plan rule (the prefill rounds, so an unchanged text must not clear the marker), pinned by a test; to state the
  prefilled number, type another number such as 12.0 (the founder may prefer blank = 0 on a mixed field). (8) With the switch
  engaged a saved-meal or recent relog creates a NEW entry through `logMeal` and loses a stored marker (pinned). (9) A
  Save after an account change is refused with "That meal changed. Open it again." and an `edit_macros_owner_changed`
  event. (10) A row with a null per-100 g value and a numeric `_std` is not produced by any writer (hand-edited cloud row only).
  Device check added to the programme's end list: log an own food with a blank protein, open its entry in Edit
  Macros (blank protein with the hint, the caption), change only calories and save (protein is not rewritten), type a
  protein and save (it stops reading unknown), move it and split it, and look at the slot chips on a small phone.
---

# A logged entry remembers an unknown value (programme step 6d-i)

## Writer / reader map

See the front matter. Before: an unknown was folded to 0 at the logger and nothing downstream could tell it from a known
0; the Edit Macros sheet prefilled every field from a rounded total and sent every field on Save. After: the entry and its
items carry the marker; every copier in this repo names it; the sheet reads it.

## Why two lists and a statement rule

The five numeric totals are rewritten by `clampMealPayloadValues`, so "unknown" cannot be a null total. An entry key alone
is not enough either: a split moves one food to a new entry, and only the item knows whether ITS food was unknown. So each
item carries `unknown` and the entry key is always derived (`entryUnknownOf`). When the user types a protein for a mixed
entry the per-food split of that number is unknowable, so only the entry key clears and the items keep theirs: a later
split or template then errs on the side of "unknown", never on the side of a made-up 0.

## B-pass (docs/reviews/custom-food-logged-unknown-bpass.md)

Two seats, no P0 or P1, four P2 and nine P3, all folded or recorded above. The finding both seats made independently was a FALSE doc claim ("the payload carries the key verbatim"): the RPC would store it, but the client builds entries from a fixed key set, so neither direction carries it. Lesson: a claim about what the server stores is not a claim about what the client sends; read the builder.

## What the mutation run found

Two real gaps (above). Both are the same shape: a protection whose only witness was written from the same mental model as the
code. B19 needed a second route; W7 needed a fixture in which the unguarded path would be VISIBLE (the writer found nothing to
write, so removing the guard changed nothing). A third finding came from writing the sheet test at all: the extracted sheet had
never been pumped, and its chip row overflowed on common phone widths.
