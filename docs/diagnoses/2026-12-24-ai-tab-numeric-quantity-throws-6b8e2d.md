---
bug_id: 6b8e2d
date: 2026-12-24
batch: food-amount-text
status: fixed
blast_radius: platform
symptom: >
  On the Log Food AI tab a meal the AI had understood read "Could not analyse" when the
  answer gave a food's amount as a number (2) or a list instead of text ("2 eggs"). Found
  while reading the code for docs/plans/food-amount-text.md, not reported by a user.
concept: >
  saved_food_resolution: the parsed items of an AI answer, as the app reads them.
sot_registry_entry: saved_food_resolution
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "food_text_analysis (the prompt asks for quantity as text; the model's JSON is passed on)", line: 598 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "AiBreakdownNotifier.analyse (item['quantity'] as String?)", line: 793 }
  - { file: lib/features/nutrition/widgets/ai_breakdown_card.dart, method: "_buildItemRow (item.quantity)", line: 263 }
hive_key_prefix: none
hive_key_formula: none
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/logged_amount_writer_to_reader_test.dart
related_bugs: []
recurrence: >
  Same class as the coach's meal_type cast (OI-493 B-pass F2): a cast on a value a model
  wrote. The numbers of the same item are read with toInt on num and did not throw.
ist_handling: >
  Not touched.
cross_account_guard: >
  Not touched.
provider_invalidations: >
  None.
telemetry_op_types: >
  None new. The throw was reported as nutrition_ai_text_analyse_failed.
forbidden_patterns_checked: >
  The scan and the coach read the same field through amountTextOf, which never casts.
proposed_fix: >
  A text stays as it is, a finite number becomes its text ("2", "1.5"), anything else reads
  "1 serving", as a missing amount always did.
regression_test_planned: >
  logged_amount_writer_to_reader_test.dart: the real analyse against a local stub server for
  2, 1.5, a missing amount, a list and a text. Three of the five were red before the fix.
impact_analysis: >
  Only answers that failed before change. No stored row and no request changes.
touched_layers_checked:
  - { tier: 1, status: fixed_in_this_batch, evidence: "nutrition_provider.dart analyse; the test above" }
  - { tier: 6, status: verified, evidence: "ai-proxy/index.ts:598 and :901, food_parser.ts:81 ask for text; no server change" }
  - { tier: 12, status: verified, evidence: "the test sends the answer over HTTP and saves the meal" }
---

# A number as an amount broke the AI tab

The prompt asks for `"quantity": "e.g. 1 scoop, 2 rotis, 100g"`. A model sometimes answers with a bare number, and `item['quantity'] as String?` then threw inside the read of the whole answer, so every food of the meal was lost to the user although the answer was good.
