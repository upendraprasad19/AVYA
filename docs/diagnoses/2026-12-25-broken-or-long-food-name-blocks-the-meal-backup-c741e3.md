---
bug_id: c741e3
date: 2026-12-25
batch: meal-sync-lost-answer (OI-741)
status: fixed
tier: full
blast_radius: platform
symptom: |
  A meal slot that holds a food whose name has half a surrogate pair (a broken emoji) or U+0000 never reaches the cloud: Postgres refuses the text, every push of the slot fails. The same for a name over 200 characters: the engine gives up on the slot (nslot_slot_too_large). The user is not told; a new phone does not get the meal. Shown on the test bench; not seen live.
concept: nutrition_slot_sync
sot_registry_entry: nutrition_slot_sync
writers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "NslotEngine.buildPayload (sent the name trimmed, refused the slot over 200 characters)", line: 427 }
  - { file: lib/core/services/sync/sync_nutrition.dart, method_or_widget: "_syncSavedMeals (name and items of a saved meal)", line: 572 }
  - { file: lib/core/services/sync/sync_community.dart, method_or_widget: "_projectCustomFood (name and serving text)", line: 574 }
readers:
  - { file: lib/core/services/sync/nutrition_slot_merge.dart, method_or_widget: "nslotCanonicalText (signs the same name) through nslotFoodName (line 61)", line: 71 }
  - { file: supabase/migrations/181_nutrition_slot_sync.sql, method_or_widget: "nutrition_slot_put (refuses length(food_name) > 200)", line: 221 }
hive_key_prefix: "nlog_, saved_meal_, custom_food_ (unchanged)"
hive_key_formula: "saved_meal_<v5 of the cleaned, lowercased, trimmed name>: the same key for every name that has nothing to clean"
sync_methods: [NslotSection.pushBody, _syncSavedMeals, _syncCustomItems]
restore_methods: [unchanged]
cloud_table: nutrition_log_items
cloud_columns: [food_name]
contract_test_path: test/sync/nutrition_slot_names_test.dart
ist_handling: ["none"]
provider_invalidations: ["none"]
telemetry_op_types:
  success: []
  failure: [sync_nslot_put, upsert_custom_food]
cross_account_guard: "n/a: no new read or write"
forbidden_patterns_checked:
  - { pattern: "a signature that moves for a name that can be sent today", absent: true }
  - { pattern: "a name cleaned in the payload and not in the signature", absent: true }
proposed_fix: |
  One reading of an item's name for the signature and the payload (nslotFoodName): without what Postgres refuses, trimmed, at most 200 characters. The phone keeps the name as typed. lib/core/utils/pg_text.dart holds the cleaning; the error reports, which had their own copy, use it. The saved meal and the custom food pushes use it too.
regression_test_planned: |
  test/sync/nutrition_slot_names_test.dart (6), test/core/pg_text_test.dart (4), one case in test/sync/custom_food_created_at_push_shape_test.dart. The fake server now refuses a broken character in the items as the real one does.
impact_analysis: |
  Signatures of names that can be sent today are the same text, pinned by a test, so no phone sends a meal again. In the cloud and on other phones a broken character is missing and a long name ends after 200 characters; on the phone it was typed on too, once another phone changes that meal.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "one helper, five callers; the tests named above pass." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "the stored name is not changed (test: 'the phone keeps what was typed')." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "read migration 181 line 221: length(food_name) > 200 is refused." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "nothing stored is changed." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "none." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "none." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "none." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "none." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "none." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "none." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "none." }
  - { tier: 12, name: "Client -> server contract", status: fixed_in_this_batch, evidence: "the name in p_items is one the server accepts for every text." }
recurrence: "The class 'one text the database refuses keeps a whole row or call from being stored': the error reports (OI-559, cleanText) and the workout notes (session_changes.dart) met it before; no diagnose doc names it for food."
related_bugs: [a6c4e2]
---

# c741e3: a broken or very long food name keeps its meal out of the cloud

## What happened
The push sent a food's name trimmed and nothing else. Postgres takes neither U+0000 nor half an emoji, so the call for that meal slot failed every time. A name over 200 characters was never even sent: the engine gave up on the slot and logged it once.

## The fix
The name is read in one place, for the signature and the payload alike, without what the database refuses and at most 200 characters long.
