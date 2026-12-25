---
bug_id: c740e2
date: 2026-12-25
batch: meal-sync-lost-answer (OI-740)
status: fixed
tier: full
blast_radius: platform
symptom: |
  Two phones on the test bench, a connection that drops after the server stored the write. (1) Log a meal, the answer to its push is lost, delete the meal: after the next sync it is back on BOTH phones (400 kcal instead of 0). (2) The mirror, found while reproducing: delete a synced meal, the answer to the delete is lost, tap UNDO: after the next sync the meal is gone on BOTH phones (0 instead of 400), and the user has lost it. Both also for one of two meals of a slot. Not seen live; nothing reports it.
concept: nutrition_slot_sync
sot_registry_entry: nutrition_slot_sync
writers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "NslotEngine._pushSlot (wrote the ledger only from an answer; now _noteSent before the request)", line: 777 }
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "NslotEngine._noteSent (the note `o` on the ledger slot)", line: 892 }
readers:
  - { file: lib/core/services/sync/nutrition_slot_engine.dart, method_or_widget: "NslotEngine.applyLocked (the one place that merges: pull, restore, push conflict)", line: 543 }
  - { file: lib/core/services/sync/nutrition_slot_merge.dart, method_or_widget: "nslotBaseAfterSent (the base after unanswered writes), nslotMergeSlot (rules unchanged)", line: 236 }
hive_key_prefix: "nslot_ledger_<date> (nutritionBox)"
hive_key_formula: "nslot_ledger_<date> = {<meal>: {rev, ua, e: {entry_id: signature}, o?: {entry_id: [signature@logged_at]}}}"
sync_methods: [NslotSection.pushBody, NslotSection.pullBody]
restore_methods: [NslotSection.restoreBody, NslotEngine.restoreSteady]
cloud_table: nutrition_logs
cloud_columns: [rev, entries]
contract_test_path: test/sync/nutrition_slot_lost_answer_test.dart
ist_handling: ["none: the slot's date is the one stored on the meal"]
provider_invalidations: ["unchanged (NutritionWriteService.invalidateAfterSync after a merge that wrote)"]
telemetry_op_types:
  success: []
  failure: [sync_nslot_put, sync_nslot_delete]
cross_account_guard: "true: the note is written through _writeLedgerShards after stale(), and stale() is asked again before the request."
forbidden_patterns_checked:
  - { pattern: "a request sent before its note is on the disk (await _noteSent stands before both remote calls)", absent: true }
  - { pattern: "a change to the five merge rules or to a signature", absent: true }
  - { pattern: "a note on a slot whose write was answered (rev moved)", absent: true }
proposed_fix: |
  The ledger slot notes, before the request, every state (signature and logged_at) this device gives each entry on top of the slot's revision ('' = left out). Where the cloud later holds an entry in exactly such a state, that state is the merge base: the cloud then counts as unchanged since the base (rule 3) and what the user did since holds. The first answer that moves the revision drops the note, because the server refuses a write that names an older one. A slot with a note counts as not sent, also when its rows equal the ledger. Kill switch disable_nutrition_sent_note (removal OI-750). Plan docs/plans/meal-sync-lost-answer.md.
regression_test_planned: |
  test/sync/nutrition_slot_lost_answer_test.dart (21 tests; 16 fail with the engine of main, run on 2026-12-25; the test of the same edit on two phones fails without the time in the note), a table for nslotBaseAfterSent in test/sync/nutrition_slot_merge_test.dart, and lost answers in test/sync/nutrition_slot_convergence_random_test.dart.
impact_analysis: |
  An answered write leaves a ledger byte for byte as before. One more box write for each slot sent. An older app version ignores the note and drops it with its next ledger write. Not settled, as before: another phone deletes the meal before this one learns that its write arrived (it looks like a write that never arrived; the meal is kept), and a full re-baseline in between. New: this phone deletes a meal and takes it back without an answer, and then another phone deletes it for good: the meal is kept, where main removes it (plan, section 3).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "engine, merge and section changed; the slot sync test files pass; analyze shows no warning." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "the note is read back after a restart of the section on the same box (test 'the app was closed in between')." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "no change." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "no change." }
  - { tier: 5, name: "Migrations applied", status: verified, evidence: "read migration 181: every accepted write moves rev by one, a delete of nothing answers ok and moves nothing; the fake server does the same." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "none." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "none." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "none." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "none." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "none." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "none." }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "no request shape changed; the random schedules end with every phone equal to the cloud." }
recurrence: "Yes: the class 'sync brings back what the user removed' (a6c4e2, e1c8b4, f4a8c2). a6c4e2 gave the meal sync its three-way merge with a ledger as the base; the base was only as good as the answers. The mirror (an UNDO taken back) is new."
related_bugs: [a6c4e2, e1c8b4, f4a8c2]
---

# c740e2: a lost answer undoes a delete or an UNDO of a meal

## What happened
The phone knows what the cloud holds from its ledger, and the ledger was written only from an answer. When the server stored a write and the answer was lost, the phone's next merge took its own write for another phone's: a meal it had sent and the user had deleted was "new from another device" and came back; a meal it had deleted and the user had taken back was "deleted by another device" and went.

## The fix
Before the request goes out, the phone notes on the slot what it sends. If the cloud later holds exactly that, content and time, it is the phone's own write, and what the user did since wins. The time matters: another phone can give the meal the same content, and that edit must not go with a delete here. The note goes with the first answer that moves the slot's revision.

## Found while testing
A delete of a slot the server does not have answers "ok" without moving the revision, and a put that is still on its way could land after it. There the note stays; the skip index keeps the phone from asking again.
