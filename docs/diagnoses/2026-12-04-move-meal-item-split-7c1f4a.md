---
bug_id: 7c1f4a
date: 2026-12-04
batch: move-meal-item (programme step 5b, OI-558 item 6)
status: fixed
blast_radius: account
related_bugs: [5b2d71, a3f6c9, d9a3f7]
recurrence: "Not a recurrence. Same writer family as moveMealLog (a3f6c9 / d9a3f7: collision merge and macroUpdates clobber): the rules they left (first free key chosen and put with no await between; clamp after any recompute) bind the new writer and are kept. The latent key defect found on the way is its own doc, 5b2d71."
symptom: |
  Founder observation 2026-12-01 (OI-558 item 6): moving a logged food to another meal slot was hard to find (tap the row, EDIT MACROS, MEAL SLOT, SAVE) and moved one WHOLE entry, so foods logged together (one AI or scan log of "dal, rice, roti") moved together. Wanted: an obvious Move action, including moving ONE food out of a combined entry.
concept: nutrition_item_move
sot_registry_entry: nutrition_item_move
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "moveMealItem (identity-guarded split, one putAll, new row first)", line: 1766 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "splitMealRows (pure: allocates the STORED totals by item weight)", line: 1687 }
  - { file: lib/features/nutrition/screens/nutrition_screen.dart, method_or_widget: "_showMoveSheet (injects the writer calls, refuses on an owner change)", line: 591 }
readers:
  - { file: lib/core/services/nutrition_read_service.dart, method_or_widget: "totalMacrosForDate sums the STORED entry totals (why the split allocates them)", line: 129 }
  - { file: lib/features/nutrition/widgets/todays_meals_card.dart, method_or_widget: "_PopulatedSlotCard: slot total from total_calories, slot time label from the earliest created_at, the MOVE chip", line: 122 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getMealsToday groups the same rows", line: 927 }
hive_key_prefix: nlog_
hive_key_formula: "nlog_<IST date>_<slot>_<hash8>[_n]; the new row's key is destinationKeyFor(date, newSlot, [movedItem]), the source keeps its key"
sync_methods: []
restore_methods: []
cloud_table: nutrition_logs
cloud_columns: []
contract_test_path: test/contracts/move_meal_item_behavioral_test.dart
ist_handling:
  - "the key's date is the stored IST date string (see 5b2d71); no DateTime in either move"
provider_invalidations:
  - "_invalidateNutritionProviders() after a successful putAll (the writer's one batch; T6 pins one call on success, none on failure)"
telemetry_op_types:
  success: []
  failure: [nutrition_write_service_move_meal_item, nutrition_write_service_move_meal_log]
cross_account_guard: "The screen's closures compare HiveUserSession.currentOwnerHash with the value recorded when the sheet opened and return invalid('owner_changed') without calling the writer; the sheet closes itself on an authUserIdTokenProvider change; the raw box asserts ownership at the write."
forbidden_patterns_checked:
  - { pattern: "DateTime.parse( / computeLogKey( inside moveMealLog or moveMealItem", absent: true }
  - { pattern: "a stored item map mutated in place (the clamp writes into item maps: the split copies them first)", absent: true }
proposed_fix: |
  A MOVE chip on every logged row of TodaysMealsCard and "Move to another meal" first in the long-press menu open one sheet: for a combined entry choose all foods together (moveMealLog) or one food (moveMealItem), then the slot. moveMealItem checks the food's identity (name, quantity, kcal) against items[itemIndex] so a stale index never moves another food, splits the entry's STORED totals by item weight (moved = clamp(round(S*v/V), 0, S), source = S - moved: the day total is exactly unchanged for AI overrides and Edit-Macros edits), gives the new entry its own entry_id and the source's date, source and created_at, stamps both rows with the same new logged_at (the slot-sync merge clock), and writes both with ONE putAll, new row first. The write order of moveMealLog stays put-then-delete with a synchronous in-flight claim.
regression_test_planned: |
  test/contracts/move_meal_item_behavioral_test.dart (T1 totals incl. pinned allocation values, T2 refusals, T3 identity and collisions, T5 key rule, T6 failure atomicity and order), test/widgets/move_meal_sheet_test.dart (T7), test/sync/nutrition_slot_split_test.dart (T8).
mutation_proof: |
  Rule 21, each mutant applied once with the match count 1 and the lib files restored byte-identical (RESTORED True each run). Writer and sync (26): recompute from items, copy the source entry_id, created_at = now, source logged_at not bumped, new logged_at old, index off by one, key from the source items, no identity guard (whole guard; quantity+kcal dropped; kcal read from raw calories), no same-slot check, no one-item delegation, base key without a free-key search, frame order swapped, sequential puts, no claim in moveMealLog, claim check removed, no claim around the split's putAll, reinstated DateTime.parse pair, put and delete started together, invalidation skipped, no clamp on the new row, no clamp on the source, source recomputed from its items, no post-commit recovery, allocation from raw calories. Survivors found and closed by new tests: M1 (an allocation-policy change still conserved by subtraction: pinned values 104/396 and 317/83), M7 (the first mutant disabled one clause only: rewritten), M19 (moveMealItem's own claim check hid moveMealLog's: a direct two-call test), M22 (name-only guard: quantity and kcal test), and, from the B-pass, M25/M26 (no fixture used a zero-calorie item with macros: added, pinned 195/105). UTC+8 manual run recorded in 5b2d71. Sheet, card and screen wiring (30): scope list for one food, current slot enabled, no latch (each guard alone survives by design, both removed reddens), chip without row id, stale code keeps open, kill switch ignored, failure closes the sheet, no owner close, label-equal slots, dead chip tap, no Atwater fallback, wrong default scope, no try/catch, no PopScope, bad_index not stale, owner rule inverted or without its null term, flag hard-coded or inverted, onMove unwired, menu case removed, one closure unguarded, kcal argument swapped; the three overlapping close guards (isCurrent, _closing, queue-once) are each redundant with the others and redden together. Sync (2): source logged_at not bumped, shared entry_id.
impact_analysis: |
  Account tier. New write shape: one entry becomes two. Readers sum stored totals (conserved), group by meal_type (both rows tagged), read created_at (kept) and entry_id (unique). Stated limitations (plan 3.4, 3.5): cross-slot push order is alphabetical, so for about one sync pass the cloud can hold the food in neither slot (steady state converges, T8 pins both orders); a concurrent edit of the source on another device resolves by logged_at and can resurrect the moved food in the source (a duplicate, not a loss); a split is not re-combined by moving the food back (OI-585). The app is not in a store, so no real user is exposed to the cross-device windows. Stated, not defects (B-pass): a row whose items all have zero calories and no macros under a positive stored total gives the moved food 0 kcal and leaves the whole total on the source (the day total is conserved); a stored negative or NaN total is garbage-in (negative: moved 0 and the clamp lowers it to 0; NaN: the whole-body catch returns fail); `bad_date` and `bad_slot` show the generic "Could not move" because a row with a non-canonical date is never rendered (readers match `date` exactly).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "writer, card chip, sheet, screen wiring; flutter analyze clean on the touched files; 75 tests green across the four new test files." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "T1/T6 read both rows back, compare totals before and after through NutritionReadService.totalMacrosForDate and prove a failed write leaves both keys as they were." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "T8 drives the slot sync (fake server): the source is pushed as an update and the new row as a new entry; a second device converges on two entries and the same day total, in both slot orders; a concurrent older edit loses to the bumped logged_at." }
---

# Move one food out of a combined meal (OI-558 item 6)

Plan: `docs/plans/move-meal-item.md` (four review rounds; round 3 found that starting `moveMealLog`'s put and
delete together loses the food on a failed put, so the claim design replaced it). Device check (programme end
list): log a two-food meal by AI, tap MOVE, move one food to another slot: both slots show their food, the day
total is exactly unchanged, relaunch unchanged; move the food back: two entries, total unchanged.
