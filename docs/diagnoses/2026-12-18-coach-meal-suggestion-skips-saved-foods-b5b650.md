---
bug_id: b5b650
date: 2026-12-18
batch: coach-one-rule-b5b
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's meal suggestions left out the user's own saved foods most of the time. On "Suggest a high protein dinner now again" the model called no tool and quoted its own foods and numbers; on "Suggest me a dinner now" it called suggestMeal with cuisine indian, and an Indian-only request offered no saved food by design; and a saved food with ordinary protein could never reach the five picks against a library ranked by protein.
concept: OI-650. Whether a saved food is offered must not depend on two choices the model makes (calling the tool, sending a cuisine). Rule 25: the app has no suggestion list, so these are the server's own rules (registry rows tool:suggestMeal, own).
sot_registry_entry: coach_meal_ask_forced_tool
writers:
  - { file: supabase/functions/_shared/meal_ask.ts, method: "forcedFirstToolFor: a PRO caller, a message that is nothing but a meal ask, a known budget of 50 to 3000 kcal", line: 73 }
  - { file: supabase/functions/_shared/tools/nutrition/suggestMeal.ts, method: "ownPicksFor (anyCuisine) and defaultHandler (the fifth place)", line: 313 }
readers:
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "chat handler: const forceFirst, passed to runToolLoop as forceFirstTool", line: 1054 }
  - { file: supabase/functions/_shared/tool-loop.ts, method_or_widget: "runToolLoop: forcedFunction on round 0 only, for a tool the request offers", line: 387 }
  - { file: supabase/functions/_shared/gemini.ts, method_or_widget: "geminiChatWithTools / _callOnceWithTools: mode ANY with the one name; the 400 fail-safe", line: 847 }
hive_key_prefix: none
hive_key_formula: "none (server only; the saved foods are the cloud rows of user_custom_foods)"
sync_methods: [none]
restore_methods: [none]
cloud_table: user_custom_foods
cloud_columns: [name, calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g, standard_serving_g]
contract_test_path: test/contracts/coach_meal_ask_wiring_test.dart
related_bugs: [e7b3d2]
recurrence: >
  Not a recurrence of a defect. The Indian-only rule was a decision of the OI-623 plan (docs/plans/coach-suggest-own-foods.md, decision 4) that the founder's web check of 2026-12-07 showed to be wrong in practice, because the MODEL sets the cuisine (no screen does). docs/diagnoses/ searched 2026-12-18 for suggestMeal, cuisine, functionCallingConfig and saved food: e7b3d2 (saved food values) is the nearest and is a different rule. The forcing of a tool is new in this repo (gemini.ts held the only functionCallingConfig, always AUTO).
ist_handling: not_applicable (no date logic; the budget is read from the snapshot the app built).
cross_account_guard: unchanged (the saved foods are still read by loadSavedFoodRows with its user filter and the per-row user check of ownFoodCandidatesOf).
provider_invalidations: none (no app code).
telemetry_op_types: none. Two log fields, no message text and no user id: suggest_meal_forced (asked, ai-proxy size line) and forced_first_tool=applied|not_applied (sent, tool-loop).
forbidden_patterns_checked: >
  A deny list for the meal ask was tried in plan v1 and v2 and dropped: two review rounds each found new false positives ("what do I have today", "what should I eat tomorrow", "suggest a dinner for my wife"). The rule is one grammar anchored at both ends, so an unknown word is a "no". The tool description and the cuisine field text are untouched (the OFF parity golden pins them; both stay true for library rows). OWN_CUISINE_NOTE is not edited (it is the switched-off text). The decision is computed into a const before runToolLoop({ so the windowed pins of coach_write_claim_wiring_test.dart still read their window. No test fake builds a GeminiToolsResult, so the new required field forcedApplied breaks none. The new source holds no non-ASCII character (the curly apostrophe is written as an escape and built from its code in the test).
proposed_fix: >
  (A) ownPicksFor no longer returns early on an Indian-only request; one note (OWN_ANY_CUISINE_NOTE), first among the own notes, only when an own pick is offered. (C) When no own pick ranks in the five and one exists, the fifth place goes to the best-ranked own pick and OWN_SLOT_NOTE says so. Switch DISABLE_SUGGESTMEAL_OWN_FOOD_REACH restores both (golden suggest_meal_pre_oi650.json, 27 requests recorded before the edit). (B) _shared/meal_ask.ts decides a forced first tool; ai-proxy reads it once and passes it to runToolLoop; round 0 sends functionCallingConfig mode ANY with the one name, later rounds AUTO. Fail-safe in geminiChatWithTools, after the thought-signature retry: a forced attempt answered with a plain HTTP 400 is re-sent once unforced; only an unforced success sets the isolate flag that stops forcing. Switch DISABLE_SUGGEST_MEAL_FORCE. Removal of both switches: OI-698. B-PASS FOLD (docs/reviews/74024becc-review.md, 5 findings, all terminal: 3 fixed, 2 stated): a forced attempt that comes back with NO reply (an empty candidate, MALFORMED_FUNCTION_CALL; not a deterministic content block) is re-sent once unforced as well, so forcing cannot turn an answerable message into an apology; the isolate flag is not touched by it.
regression_test_planned: >
  supabase/functions/_shared/tools/__tests__/suggestMeal_own_foods_test.ts (the OI-650 block: the cuisine note and its place, the fifth place, index 4, five or fewer, unknown protein, unknown carbs under a cap, the protein note, the golden under the switch, the switch's exact string), supabase/functions/_shared/meal_ask_test.ts over testdata/meal_ask_fixture.json (124 messages, run twice), supabase/functions/_shared/gemini_forced_function_test.ts (9 request scripts), supabase/functions/_shared/tool-loop_forced_first_tool_test.ts, test/contracts/coach_meal_ask_wiring_test.dart (presence: ai-proxy cannot be imported by a test). MUTATION PROOF (self-attested; mut_b5b.py: each applied once with match count 1, the named test file run, the file restored; one mutant applied by hand after its needle did not match, which also showed the file held a literal curly apostrophe, now an escape): 46 mutants, every one red, none by a compile error (tests red in brackets). Tool: the early return restored (3); the cuisine note with no surviving pick (1), without indianOnly (2), pushed instead of put first (1); the own pick placed first (3); the last own pick taken (1); placed from index 0 (9) and from index 4 (1, the slot note); the slot note after the food-type note (1); the switch inverted (9), not reaching ownPicksFor (2), not reaching the place (2). Meal ask: the start anchor dropped (1), the end anchor dropped (1), the 160 bound dropped (1), a g flag (2), the apostrophe not normalised (1), each mandatory "for <meal>" made optional (1 each, four patterns), can / do allowed without it (1), 50 made exclusive (1), the 3000 bound dropped (1), the subtraction reversed (2), the tier check dropped (1), targets_are_default ignored (2), the switch argument ignored (1), the switch read as "not false" (1). Loop: forced on every round (1), the offered-tool check dropped (1), the log always "applied" (1), the log on every round (1). Gemini: the 400 re-send removed (3), still forced (3), the flag set before the re-send answers (1), the flag never read (1), the signature clause removed (1), allowedFunctionNames dropped (8), forcedApplied read from the option (3), the re-send on 429 too (1), the no-tools guard removed (1), forcing cleared only on success (1). ai-proxy: the switch negated (1), the decision not passed (1). B-pass fold, 7 more, all red: the no-reply re-send removed (2), done for a content block too (1), done when nothing was forced (1), setting the isolate flag (2); the 400 re-send carrying the raw history (1); a missing calorie target read as 2000 (1); other verbs accepted (1).
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes; one new Dart contract test reads server source." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no local state involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is written or migrated; user_custom_foods is read as before." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy is the one bundle whose behaviour changes (the only caller of runToolLoop and geminiChatWithTools); deployed from the merge commit after the merge, the live version read first as the rollback. DONE 2026-12-18 03:44 IST: ai-proxy v146 to v147 from 062328e46 (PR 557), read back file for file equal to that commit, booted (the module answered its own 401 to an anon bearer); rollback source: main at 384a06a14 (v146). No forced meal ask had run yet at that time. Six other bundles carry gemini.ts and never reach the changed path; they are not redeployed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron-dispatched function reaches the changed code." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: verified, evidence: "two new optional secrets, both absent in production (absent = the new behaviour): DISABLE_SUGGESTMEAL_OWN_FOOD_REACH, DISABLE_SUGGEST_MEAL_FORCE; each test pins the exact string true." }
  - { tier: 11, name: external_services, status: fixed_in_this_batch, evidence: "the Gemini request gains functionCallingConfig mode ANY with allowedFunctionNames on round 0 of a clear meal ask; nothing in the repo proves the model accepts it, so a plain HTTP 400 is re-sent unforced (gemini_forced_function_test.ts). The first production meal ask shows which: forced_first_tool=applied, or the 'forced function refused' line." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the snapshot keys the budget is read from (daily_targets.calories, today_nutrition.calories_logged, targets_are_default) are the ones the app builds (ai_snapshot_builder.dart) and the tool's own text already names; a snapshot without them forces nothing." }
impact_analysis: >
  A PRO user who asks the coach only for a meal idea now always gets the tool's answer: their food type, their diet strategy and their saved foods. A saved food is offered on an Indian-only request and one of the five picks is the user's best saved food when none ranks in. Stated: a free caller is unchanged (suggestMeal is a PRO tool); a meal ask with a lead-in, a second request or a word the grammar does not know ("I had a heavy lunch, what should I eat for dinner?", "what should I eat tomorrow") is left to the model as before; a meal ask in another language than English or the few Hinglish forms is not forced; whether this model accepts a forced call is unproven until the first production ask, and the fail-safe answers unforced if it does not.
---

# The coach's meal suggestions skipped the user's saved foods

See the front matter. Plan: `docs/plans/coach-one-rule-batch5.md` (PR 2, converged at plan review 3).
