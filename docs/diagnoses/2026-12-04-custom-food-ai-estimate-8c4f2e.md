---
bug_id: 8c4f2e
date: 2026-12-04
batch: custom-food-ai-estimate
tier: m_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 6c (OI-558 item 4). Adding a custom food meant looking up or guessing calories, protein, carbs, fat
  and fiber by hand. 6a made a blank value UNKNOWN (never 0), so the sheet could leave values blank, but nothing
  helped fill them. The new "ESTIMATE WITH AI" button fills the blank values from the name and the standard serving
  with the same `food_text_analysis` call the Log Food AI tab makes. The risks this step exists to contain: a result
  landing on a field the user typed during the call, a result landing on a different food after the name or the
  weight changed, a double tap spending two daily units, an implausible model answer saved as a real value, and a
  filled field that would later drift (rounded text converted again on Save, or left behind by a weight edit).
concept: >
  Not a new bug class. Applies 2.188 (an unknown is a present null, never 0), the Hive-first / single-writer rule
  (the sheet still saves only through `CustomFoodNotifier`) and the sheet's clean/dirty seed-text rule of 6a. The one
  new pattern (a filled field is made CLEAN by storing the per-100 value and seeding the text) is recorded in the
  nested CLAUDE.md row `custom_food_estimate`.
sot_registry_entry: >
  custom_food_mutations (6c paragraph names the four new test files; behavioral_test_path unchanged); ranges
  recomputed by anchor.
writers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "_estimate / _landEstimate: capture before the first await, the in-flight flag set before the awaited gate, one SingleFlight per food, fill only fields blank at the tap and still blank, per-100 conversion with the REQUEST's amount, _stored / _seed / controller text set together, tick + invalidate whether or not the sheet is open", line: 574 }
  - { file: lib/features/nutrition/widgets/custom_food_estimate_controls.dart, method: "CustomFoodEstimateControls — button, cost line, note, notice (inline, never a SnackBar)", line: 12 }
  - { file: lib/features/nutrition/services/custom_food_estimator.dart, method: "CustomFoodEstimator.estimate — the same ai-proxy food_text_analysis body as the Log Food AI tab, status-keyed classifier, surface copy only, telemetry before the copy; aiTextLogTickProvider", line: 88 }
  - { file: lib/features/nutrition/services/custom_food_estimate.dart, method: "estimateRequestText, parseEstimate (every untrusted shape unknown, plausibility limits shared with the Save validator, set-level checks), shouldFillMacros", line: 1 }
  - { file: lib/features/nutrition/services/food_text_usage_gate.dart, method: "passesFoodTextUsageGate — ONE usage gate for the Log Food AI tab, its mic and this button", line: 1 }
readers:
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "_save — a clean filled field saves its stored per-100 value, a dirty one converts typed text (6a, unchanged)", line: 700 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "aiTextLogRemainingProvider — invalidated after a succeeded estimate so the chip counts it", line: 1612 }
  - { file: lib/core/services/custom_food_rules.dart, method: "kCustomFoodCaloriesPer100Min/Max, kCustomFoodMacroPer100Max, kCustomFoodFiberPer100Max — the SAME limits the Save validator reads, so a filled field is saveable by construction", line: 1 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "type food_text_analysis (UNCHANGED): trg_food_text_rate_limit counts one unit per call, insert-first, refunds a transport failure; the reply has no normaliser", line: 1 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged. The estimate writes only controller text and sheet state; nothing is stored until Save."
sync_methods: [none added]
restore_methods: [none added]
cloud_table: none
cloud_columns: "none. No migration, no Edge Function change, no deploy."
contract_test_path: test/contracts/custom_food_estimate_behavioral_test.dart
related_bugs: [6a7e2c, 7d3f9a, b3c7d4]
recurrence: >
  Not a recurrence. Adjacent: 2.188 (unknown vs 0), the race-test lesson of `feedback_race_test_needs_a_window_mutate_no_lock.md`
  (the in-flight flag is set before the awaited gate, and the test taps twice during the call), and the OI-428
  question (this is the SECOND client call site of `food_text_analysis`; neither passes `spendsQuotaPerCall`).
ist_handling: not_applicable — no date key is read or written; the daily cap is the server's.
cross_account_guard: >
  The result is held in widget state and written to nothing until Save; Save goes through the existing owner-checked
  writer. The counter tick is the existing per-user usage counter.
provider_invalidations: "aiTextLogRemainingProvider after a succeeded call (also when the sheet closed mid-call: the container is captured before the first await)."
telemetry_op_types: "food_ai_call_initiated / food_ai_call_succeeded / food_ai_call_failed with fn=custom_food_estimate; recordNonFatal reason custom_food_estimate."
forbidden_patterns_checked: >
  No Supabase call from a widget (the estimator goes through SupabaseService.callFunction). No API key client side.
  No new Hive key or box. No SnackBar (the sheet is a modal with no Scaffold). Release errors: the message shown is
  surface copy only, never an exception text. No change to plan_generator.dart.
proposed_fix: >
  Button under the unknown-values help. One estimate fills only the values blank at the tap and still blank when the
  answer lands; a filled value is stored as per 100 (the request's amount) and shown as the serving text, so the field
  is CLEAN: it follows later weight edits and an untouched Save keeps the exact value. If the name, description, unit
  or weight changed, the result is discarded with a notice; if the AI's calories differ from the typed ones by more
  than 25 % nothing is filled. It counts as ONE AI text log (client tick and server trigger); the tick and the chip
  refresh happen for every succeeded call, filled or not, open or closed.
regression_test_planned: >
  test/contracts/custom_food_estimate_behavioral_test.dart (17: request text, parse limits, set-level checks,
  shouldFillMacros), test/contracts/custom_food_estimator_behavioral_test.dart (12: body shape, classifier, copy,
  telemetry, refresh), test/contracts/food_text_usage_gate_test.dart (the shared gate, both callers),
  test/widgets/custom_food_estimate_sheet_test.dart (the sheet: disabled without a name, typed-during-call kept,
  clean fields follow a weight edit and Save keeps 200 kcal per 100 g, a changed name discards and still ticks, a
  failure ticks nothing and clears the flag, a sheet closed mid-call still ticks, one call for two taps).
  MUTATION PROOF (SELF-ATTESTED; applied once each, match count checked, file restored and diffed against a saved
  copy): sheet mutants: button enabled with no name: red; in-flight flag not set: red; the blank-at-tap check and the
  still-known check each removed ALONE: green (each alone covers a typed value: redundant, not a gap), BOTH removed:
  red; the per-100 stored value not kept (field dirty): red; the tick moved behind the mounted check: red. 5 of 5
  distinct protections red; 2 single-guard mutants survive by design (the pair is the protection).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "estimate rules, estimator, shared usage gate, sheet wiring, controls widget; the four new test files and the existing sheet / logger tests green; whole-project flutter analyze --no-fatal-infos shows no warning or error." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the sheet test runs on real Hive: a filled field saves 200 kcal / 40*100/150 g carbs per 100 g; nothing is written before Save." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "ai-proxy unchanged; no deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the body is exactly {type: food_text_analysis, text}, the same as AiBreakdownNotifier.analyse; the server's trigger counts the unit (migration 129); the 429 body 'Daily food analysis limit reached' is classified by status. A live call is on the device-check list." }
impact_analysis: >
  Stated limits: (1) The sharing gate for an AI-filled food was dropped (a fill is cosmetic: the founder may veto
  and ask for a persisted provenance flag plus a share block). (2) An AI-filled APPROVED or already submitted food
  can gain only what a blank allows (fiber); the lock is step 4c (OI-588). (3) `spendsQuotaPerCall` is not passed, like
  the existing food-text site: OI-428 (founder decision pending) now covers both `food_text_analysis` client call sites. (4) Step 7 (AI food
  log and Coach use saved values) must NOT treat this estimate call as a saved-name lookup (E5). (5) The estimate is
  only as good as the model: the note says "Check the numbers, then save", every value is editable. (6) A 200 with no usable
  estimate is billed by the server (insert-first) but not ticked by the client, like the AI tab: the chip can read higher
  than the server's count, never lower, and the server's 429 is the authority. (7) The shared gate is not byte-identical to
  the old method: `onFree` now returns when the context is gone before opening the paywall (it used a defunct context
  before); nothing else differs. (8) Typed calories of 0 count as known but send no calorie hint; a calorie value
  erased during the call leaves calories blank while macros fill (Save then asks for calories); a weight erased at the
  moment the answer lands discards it with the tap-again notice (the unit was spent). All three are visible to the user.
---

# "Estimate with AI" fills the blank values of a custom food (programme step 6c)

## Writer / reader map

See the front matter. The sheet is the only place the estimate lands; nothing is stored before Save, and Save reads
the same clean/dirty fields as before (6a).

## Why a filled field is clean

If the filled text were treated as typed (dirty), Save would convert the ROUNDED text again (a 4.6667 per 100 value
shown as 7 would save as 4.6667 only by luck) and a later weight edit would leave it behind. Storing the exact per-100
value and seeding the controller text with the serving text makes the filled field behave exactly like a stored one.
Test: 300 kcal for 150 g follows to 600 at 300 g, and Save stores 200 per 100 g.

## Concurrency

Everything the call needs (name, description, unit, amount, the blank set, the known calories, the container, the
subscription state) is captured before the first await; the in-flight flag is set before the awaited usage gate. A
second tap during the gate or the call starts nothing. A result lands only on fields still blank and only when the
food is the same; a sheet closed during the call still ticks the counter and refreshes the chip (the server
counted it).
