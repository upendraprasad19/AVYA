---
bug_id: e7b3d2
date: 2026-12-05
batch: saved-food-values
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 7 (OI-558 item 4, founder observation 2026-12-01: "the AI log ignores my custom foods"). A user who
  saved "Amul Shake" (250 ml, 60 kcal per 100) and then types "amul shake" into the AI tab, or tells the coach "I had my
  amul shake", gets the MODEL's estimate of a generic shake, not the user's own values. Writers and readers: the AI tab
  posts only `{type: 'food_text_analysis', text}` (`AiBreakdownNotifier.analyse`, `nutrition_provider.dart:696`) and
  the `food_text_analysis` branch of `ai-proxy` reads no user food and returns the model's JSON verbatim; the coach tool
  `logMealByText` calls `parseFoodText(args.description)` and ignores its `ctx`. No code under `supabase/functions` read
  `user_custom_foods` for logging. The coach stores the payload's `total_calories` / `total_protein_g` as OVERRIDES
  (`coachToolOverrides`, `coach_meal_log.dart`), so a model total beside saved item rows would log the model's guess.
concept: >
  Bug class 2.191 (a key the model can type reaches storage because the reader trusts the reply's shape), plus the rule-25
  requirement that the coach and the app use one rule. ONE server rule (`_shared/saved_foods.ts`) serves both doors;
  the model keeps its own estimate and only NAMES a saved food (a short ref and an amount); the server computes the values.
sot_registry_entry: saved_food_resolution
writers:
  - { file: supabase/functions/_shared/saved_foods.ts, method: "resolveSavedFoodItems: the ONLY producer of saved_food_id, quantity_g and unknown on an item; strips every stray key from every item when candidates exist", line: 375 }
  - { file: supabase/functions/_shared/food_parser.ts, method: "applySavedFoods: the coach door; recomputes the four meal totals from the final items when at least one item resolved", line: 129 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "food_text_analysis branch: the read after the reservation (use_saved_foods === true and not DISABLE_SAVED_FOOD_LOOKUP), the resolver behind its own try", line: 508 }
  - { file: supabase/functions/_shared/tools/nutrition/logMealByText.ts, method: "buildLogMealIntent: the coach read, fail-open, then the parser resolves", line: 57 }
readers:
  - { file: lib/core/services/saved_food_item.dart, method_or_widget: "savedFoodExtrasOf: accepts quantity_g and unknown only with a non-empty saved_food_id", line: 32 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: "AiBreakdownNotifier.analyse (reads the extras, sends use_saved_foods true), updateItem (a typed field clears its own marker), _saveMealOnce (real grams, the marker on the item and the entry)", line: 696 }
  - { file: lib/features/ai_coach/services/coach_meal_log.dart, method_or_widget: "coachItemsFromParsedMeal: the coach door reads the same extras", line: 98 }
  - { file: lib/features/nutrition/widgets/ai_breakdown_card.dart, method_or_widget: "the item row: caption, '?' for an unknown macro, the edit sheet prefills it blank", line: 1 }
  - { file: lib/features/ai_coach/widgets/coach_meal_items_view.dart, method_or_widget: "CoachMealItemsView: '?' and the caption for an unknown macro", line: 1 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged (nlog_<IST date>_<slot>_<8 hex>[_n])."
sync_methods: [none changed: a logged entry reaches the cloud through the 6d-ii slot sync, which already carries unknown_fields]
restore_methods: [none changed]
cloud_table: user_custom_foods (read only, service role, explicit columns, .eq user_id)
cloud_columns: "none added; read: id, name, calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g, fiber_per_100g, calories_std, protein_std, carbs_std, fat_std, standard_serving_desc, standard_serving_g, weight_unit, created_at"
contract_test_path: test/contracts/saved_food_values_behavioral_test.dart
related_bugs: [d6e1a9, 5d8e2a, c3f7d1, 8c4f2e, 7d3f9a]
recurrence: >
  Not a recurrence of one bug; a sibling of 2.190 (the marker the logged entry keeps, 6d-i/ii/iii) which this step FILLS for an
  AI-parsed item, and of 2.50 (an assertion on a response whose author is not the code under test): the reply of a model is
  text a user can steer, so a key the client treats as server truth has exactly one producer. 6c (`8c4f2e`) is the other
  `food_text_analysis` client and must stay excluded: it sends no `use_saved_foods`.
ist_handling: not_applicable — no date key is read or written; the meal keeps the existing IST day rules (`logMeal` unchanged).
cross_account_guard: "the server read is `.eq(user_id)` over the service-role client and a post-filter on the row's own user_id; the client writes through the unchanged `NutritionWriteService.logMeal`, whose owner guard is untouched."
provider_invalidations: "None added: `_saveMealOnce` already goes through logMeal, which invalidates the registered set."
telemetry_op_types: "None added: a failed read is no candidates (logged by name only); the AI call's existing food_ai_call_* events are unchanged."
forbidden_patterns_checked: >
  No key client-side (all AI through the Edge Function); no Supabase or Hive call from a widget; no migration; no live write;
  no new Hive box or key; the lookup is bounded (1500 ms) and fail-open, after the reservation (a capped request pays no read);
  the model never sees a uuid (short refs) and its stray keys never survive; no second copy of the rule (the coach and the app
  share `saved_foods.ts` and one fixture); the 6c estimate call still sends exactly {type, text}.
proposed_fix: >
  `_shared/saved_foods.ts` (plan `docs/plans/saved-food-values.md` v3, two review rounds, four seats): candidates (the user's
  newest 200 rows, names of 3 to 64 characters matched on a Unicode-aware key, longest first, at most 5, calories computable),
  a fenced prompt block with refs, a pure resolver. The model keeps its own estimate and adds `saved_ref`, `amount`,
  `amount_unit` for an item that IS a listed food; the server replaces that item's name, quantity text, calories and macros
  with whole numbers computed from the saved per-100 values (a blank macro becomes 0 plus an `unknown` marker), and adds
  `saved_food_id` and `quantity_g`. The AI tab opts in with `use_saved_foods: true`; the coach always resolves; the secret
  `DISABLE_SAVED_FOOD_LOOKUP` turns both off (removal OI-622). Nothing resolved = the reply and the prompt are byte-identical
  to the ones before the step (golden `food_parser_prompt_pre_step7.json`). The coach's four totals are recomputed from the final
  items. The client reads the extras through one function and stores real grams and the unknown marker through the unchanged
  writer. No unit is stored on the logged item (no reader exists). `suggestMeal` does not offer the user's foods (OI-623, a
  founder question).
regression_test_planned: >
  Server: `_shared/saved_foods_test.ts` (30 tests: fixture parity both ways, matching, spans, candidate filter, resolution cells, strays with and without candidates,
  prompt and its escaping, size, read order and fail-open, the stored name, tiny and hex amounts, the switch), `_shared/food_parser_saved_foods_test.ts` (9: golden prompt and limit with no candidates,
  with-candidates prompt and 1200, resolved item and recomputed totals, `applySavedFoods` edges and strip, `buildLogMealIntent` happy path and fail-open, the tool's REAL intent builder end to end).
  Client: `test/contracts/saved_food_values_behavioral_test.dart` (6: the coach builder both shapes; the AI tab over real HTTP asks with
  `use_saved_foods: true` and reads the extras only for the saved item; a real Hive save stores the grams and the marker on the item and the
  entry; a typed number clears only its own marker, an untouched save keeps it), `saved_food_item_rules_test.dart` (12), `saved_food_parity_test.dart` (12,
  the app's own functions over the SAME fixture the Deno test reads), `saved_food_values_ai_proxy_wiring_test.dart` (5, presence only, labelled), `test/widgets/saved_food_unknown_card_test.dart` (7: the card's caption and '?' columns, the sheet's blank field and hint, an untouched and a typed SAVE, digits only, the coach view).
  Two existing source-grep pins were repointed, not loosened (`counter_increment_on_analyse_test.dart`: the 100.0 sentinel is now the fallback of
  `item.quantityG ?? 100.0` and `extras.quantityG ?? 100.0`).
  MUTATION PROOF (SELF-ATTESTED; the runners lived in the session scratchpad and are not committed): 45 live mutants in three runs (25 at build, 10 widget and helper mutants W1 to W10 and 10 server mutants F1 to F10 after the B-pass fold, all listed below), each applied once with its
  match count asserted to be exactly 1 and the file restored from a backup copy after every run (md5 of every touched file equal before and after);
  ALL 45 red. Client (11, runs of the two client files): use_saved_foods key dropped (1 red), sent as a string (1), analyse ignores the extras (3), save back to
  the 100.0 sentinel (1), save drops the unknown mapping (2), updateItem clears every marker (1), clears none (1), extras trusted without a saved_food_id (5),
  grams cap dropped (1), coach builder ignores the grams (1), ignores the marker (1). Server (14): coach totals not recomputed (1 red), foreign ref accepted (2), stray
  keys not stripped (5), same food used twice (1), grams cap dropped (1), unknown not marked (2), values not whole numbers (2), coach read ignores the switch (1),
  coach output limit not raised (1), and, against the wiring pin: opt-in truthy (2), ai-proxy ignores the switch (1), resolver outside its own try (1), output
  limit not raised (1), read moved before the reservation (1). The wiring pin is a source grep and proves PRESENCE and ORDER only; the behaviour of the shared
  rule is run by the Deno tests.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "AiFoodItem / analyse / updateItem / _saveMealOnce, the breakdown card, coachItemsFromParsedMeal, CoachMealItemsView; 25 mutants red; flutter analyze --no-fatal-infos on the whole project has no error or warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "a real-Hive save (nwsTestSetup) stores quantity_g and the item and entry markers; the row shape is the 6d-i one, unchanged." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read-only: user_custom_foods columns and the (user_id, lower(name)) unique index are the ones the plan section 0 names (live select 2026-12-05); no migration." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live SELECT 2026-12-05: 2 rows, none _std-only, none without serving grams, none ml, none over 64 characters (the plan's edge cases are fixtures, not live data)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "ai-proxy is NOT deployed by this batch: the deploy needs the founder's own go (CLAUDE.md 4.3) and also carries the merged 6d-iii manual sentence; until then the live ai-proxy ignores use_saved_foods and the app's reading of the extras is inert." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the loopback test posts the real body and reads a real reply shape through analyse; the Deno tests run the same resolver for both doors over one fixture; a device check is bunched at the programme's end." }
impact_analysis: >
  Stated limits. (1) Version skew: a client older than this step never sends `use_saved_foods`, so the AI tab keeps today's behaviour; a new client
  against an ai-proxy that is not deployed yet sends an extra key the old server ignores (no error). The coach reads `quantity_g` / `unknown` only with a
  `saved_food_id`, so an old server's reply is read as before. (2) The coach `description` is the coach model's paraphrase, so a miss is fail-open
  (today's estimate). (3) A saved food that has only `_std` values and no serving grams is read as known by the app and as not computable by the server
  (an own: row in `docs/architecture/coach-one-rule.md`; the fixture row has `divergence: true`). (4) `suggestMeal` does not offer the user's own foods: OI-623.
  (5) The switch `DISABLE_SAVED_FOOD_LOOKUP` and its two reads are removed by OI-622 after the device checks. (6) The founder-owned live step is the `ai-proxy`
  deploy (also carries the 6d-iii sentence); the device check (log "amul shake" on the AI tab and ask the coach to log it; a food with a blank protein shows the caption
  and '?', a typed number clears only that field) joins the programme's end list.
---

# The AI food log and the Coach use the user's saved food values (programme step 7)

## Writer / reader map

See the front matter. Before: the model's estimate was the only source for an AI-parsed item. After: the server resolves the items the model names as one of the user's
saved foods and computes their values; the client reads the resolved keys through one function and stores real grams and the unknown marker through the unchanged writer.

## Why the model keeps its estimate, and why totals are recomputed

Round 1 found three P1s in the first draft: a prompt that left a fallback item with no numbers (a miss would log zeros), coach totals stored as overrides (a model total beside saved rows
would log the model's guess), and a persisted unit nobody reads. The design answers each: the model still gives its own numbers for every item and only ADDS a ref and an amount for a listed
food; the server replaces that item's numbers; the four coach totals are recomputed from the final items; no logged-item unit is stored (the resolved item's `quantity` text names it on the AI tab).
Round 2 found no P0 or P1 and eleven P2s (short refs, stripping strays, the name-matching pipeline, caps, the `_std` rule, resolver ordering, the fail-open read, the registry shape), all folded.

## Review fold (B-pass on `c0aa29dbd`, `docs/reviews/saved-food-values-bpass.md`)

Two fresh seats, no P0 or P1, thirteen findings, one false alarm (a claim about `int.tryParse` and whitespace, disproved by a probe: Dart ignores the padding). Folded in the fold commit:

- **A key a model typed reached the client when no food was listed** (seat A P2-1, bug class 2.191 itself): the resolver now strips the six keys with no candidates too (a clean reply is the same object), `ai-proxy` runs it for every reply, `applySavedFoods` no longer returns early. A pin forbids a candidate-count guard in front of the call. The registry's "ONLY producer" claim is true for every branch now.
- **The logged name** is the name the user saved (`shownName`), not the prompt-sanitised one; **a tiny amount** (under 0.1 g) and **hex or exponent amount strings** stay the model's estimate; **the serving description** is JSON-escaped in the prompt like the name.
- **Client:** the "unknown" hint did not fit a fifth of the sheet (about 50 px at 12 px), so the hint is "?"; the number fields take digits only (`-5`, `+5` and `0x10` do parse in Dart); widget tests exist for every changed widget; the match-key row is read on both sides.
- **Mutation proof of the fold (self-attested):** widget and helper mutants W1 to W10 (caption dropped 2 red, protein '?' dropped 1, unknown prefilled 2, hint a word 1, `stated` never clears 2, formatter removed 2, coach '?' dropped 1, coach caption dropped 1, every text a statement 2, verb never plural 2) and server mutants F1 to F10 (strays not stripped with no candidates 2, resolver only with candidates 1 (the wiring pin), resolved item takes the prompt name 1, minimum grams dropped 1, strict amount strings dropped 1, serving description not escaped 2, coach strip only with candidates 1, id tiebreak dropped 1, default deadline raised 1, coach builder gets no loader 1); each applied once (match count 1), every touched file restored byte-identical (md5), all red.
