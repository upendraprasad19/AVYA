---
bug_id: 5b2d71
date: 2026-12-04
batch: move-meal-item (programme step 5b, OI-558 item 6)
status: fixed
blast_radius: account
related_bugs: [157d0c]
recurrence: "Recurrence of the IST date-key class (157d0c, debugging class 2.2): a writer builds a day from `DateTime.parse('YYYY-MM-DD')` (LOCAL midnight) and then applies an IST shift to that instant. 157d0c fixed the logging and read sides; moveMealLog, written later (obs 1, 2026-09-20), copied the old pair. Known-good fix applied: key from the stored IST date STRING, no DateTime."
symptom: |
  Found by reading, not reported (no user is east of IST yet). `NutritionWriteService.moveMealLog` built the destination key with `computeLogKey(istDate: DateTime.parse(dateStr), ...)`. `DateTime.parse('2026-12-04')` is LOCAL midnight; `computeLogKey` then takes `istDateStr` of that instant (a +5:30 shift). On a device whose UTC offset is GREATER than +5:30 (UTC+8; also UTC+5:45 Nepal: local midnight 12-04 is 12-03 18:15Z, +5:30 = 12-03 23:45) the key names the PREVIOUS day (`nlog_2026-12-03_lunch_<hash>`) while the row's `date` stays `2026-12-04`. The row is still read by `date`, so nothing shows wrong; the key collides with that previous day's real rows (the occurrence suffix hides it) and breaks the slot sync's invariant that a row is never stored under a key naming a slot or day it is not in (`nslotPlaceKey`: a second device re-derives another key for the same entry). Zones at or west of IST (every Indian user, and the US) were unaffected.
concept: nutrition_log_retag
sot_registry_entry: nutrition_log_retag
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "moveMealLog (key built from DateTime.parse + computeLogKey, before the fix)", line: 463 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "destinationKeyFor (the one key rule moveMealLog and moveMealItem share after the fix: logKeyForMaps(dateStr, ...) + firstFreeLogKey, no DateTime)", line: 1679 }
readers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "nslotPlaceKey re-derives a key when a row's key does not name its slot", line: 1 }
  - { file: lib/core/services/nutrition_read_service.dart, method_or_widget: "loggedRowsForDate reads by the row's date field, never the key (why nothing looked wrong)", line: 100 }
hive_key_prefix: nlog_
hive_key_formula: "nlog_<IST date>_<slot>_<hash8>[_n] — unchanged on IST; the date segment now equals the row's `date` in every time zone"
sync_methods: []
restore_methods: []
cloud_table: nutrition_logs
cloud_columns: []
contract_test_path: test/contracts/move_meal_item_behavioral_test.dart
ist_handling:
  - "key date = the stored IST date string, validated ^\\d{4}-\\d{2}-\\d{2}$ (a non-canonical date is refused, `bad_date`); never DateTime.parse"
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [nutrition_write_service_move_meal_log]
cross_account_guard: "Not applicable: no ownership logic changed (the raw box asserts ownership as before)."
forbidden_patterns_checked:
  - { pattern: "DateTime.parse( or computeLogKey( inside moveMealLog / moveMealItem", absent: true }
proposed_fix: |
  `destinationKeyFor(dateStr, slot, itemMaps, taken)` = `firstFreeLogKey(taken, logKeyForMaps(dateStr, slot, itemMaps))`, pure, used by `moveMealLog` (its parse + `computeLogKey` pair removed) and by the new `moveMealItem`. `logKeyForMaps` embeds the stored IST date string as is, so the key is byte-identical to the old one on IST for a canonical date and correct in every zone. A non-canonical stored `date` returns `invalid('bad_date')` (it used to throw or key wrongly).
regression_test_planned: |
  test/contracts/move_meal_item_behavioral_test.dart T5: (i) destinationKeyFor equals `computeLogKey(istDate: utcDateOfIstDateStr(date))` for five golden item sets x four slots, in the process's zone; (ii) a comment-stripped source ban: `moveMealLog` and `moveMealItem` contain no `DateTime.parse(` and no `computeLogKey(` (the test that goes red in CI, which pins IST and so cannot see the zone itself); (iii) both writers produce a key whose date segment is the row's date.
mutation_proof: |
  Mutant "reinstate the DateTime.parse + computeLogKey pair in moveMealLog" (match count 1): the source-ban test goes red in CI (IST). Manual run recorded here: with the pair reinstated and the process zone set to Asia/Singapore (UTC+8), `TZ=Asia/Singapore flutter test test/contracts/move_meal_item_behavioral_test.dart` reddens the date-segment assertions (key names 2026-12-03); with the pair and IST it stays green, which is why the source ban exists.
impact_analysis: |
  Account tier (the writer file). On IST the key is unchanged, so no stored row, golden or test moves. Rows already written under a wrong-day key by a device east of IST stay (they are valid rows read by `date`); no migration, because no such device exists yet (the app is not in a store) and the rows are not wrong data, only a mis-named key.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "nutrition_write_service.dart moveMealLog + destinationKeyFor; analyze clean; the retag contract tests and nlog_repeat tests green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "T5(iii) reads the row back and compares the key's date segment with its date." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The slot sync reads rows by entry_id and date, not by key; nslotPlaceKey tolerates a key that does not name the slot (read in plan review round 1)." }
---

# moveMealLog names the previous day's key east of IST

Writer and readers by file:line are in the front matter. Plan: `docs/plans/move-meal-item.md` section 2. The
fix rides with step 5b because the new `moveMealItem` needs the same key rule, so both moves share
`destinationKeyFor` and the defect cannot be copied again.
