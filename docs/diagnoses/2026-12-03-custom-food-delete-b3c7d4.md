---
bug_id: b3c7d4
date: 2026-12-03
batch: custom-food-delete
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 4b (OI-577: delete a custom food). A custom food could be created and (since
  4a) edited but never removed: a wrong or duplicate food stayed in "Your foods" and in the food
  search forever, and nothing under `lib/` issued a `delete()` on `user_custom_foods`. A delete
  that only removed the Hive keys would not stick: `_restoreCustomFoods` writes every cloud row
  of the user whose id or name is not held locally and the push re-sends every local row, so the
  food returns at the next restore and the cloud row keeps feeding the community review queue.
  Building the delete exposed a hazard class of its own: a delete that is queued FIRST (so a
  crash loses nothing) leaves a window in which the queue entry exists while the original keys
  are still there, and a drain that judges that state itself (an entry plus a present row = a
  re-create, so drop the entry) silently loses the delete.
concept: >
  Bug class 2.186: a second actor judging a writer's half-finished delete (the drain against the
  writer's queue-first order), with the single-flight, request-bound and account-swap hazards
  around it. Fix pattern in `.claude/skills/debugging/bug-classes.md`.
sot_registry_entry: >
  custom_food_delete (new; behavioral_test_path set). custom_food_mutations cites re-pointed (the
  writer region gained the create / edit cancel).
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "deleteCustomFood / _deleteCustomFoodLocked / settleQueuedCustomFoodDelete — queue FIRST, then every local key of the id; settle is the ONE judge of a half-done delete, under _withCustomFoodLock", line: 1288 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "_upsertCustomFoodLocked — create and edit cancel a queued delete of the id they write before their put", line: 1118 }
  - { file: lib/core/services/pending_custom_food_deletes.dart, method: "PendingCustomFoodDeletes: add (no-op for a queued id), read (total), isQueued, remove by (id, deleted_at_ms), cancelFor (does not swallow), drained (in-memory per-user set)", line: 1 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_drainPendingCustomFoodDeletes + the single-flight _syncCustomItems + bounded upserts + the restore skip", line: 110 }
  - { file: lib/core/services/sync_service.dart, method: "_customItemsSlot, kCustomItemRequestTimeout, the two debug seams, _onUserChanged resets", line: 836 }
  - { file: lib/core/services/sync_flags.dart, method: "customFoodDeleteEnabled — opt-out switch disable_custom_food_delete (debug builds only, OI-95; removal OI-583)", line: 178 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method: "_ownFoods — a deleted food's keys are gone, so list, search, diet-chart food search and getById stop returning it", line: 69 }
  - { file: lib/features/nutrition/widgets/your_foods_section.dart, method: "listens to customBox; the chip disappears", line: 133 }
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "edit mode: DELETE FOOD, the confirm dialog, the _deleting flag", line: 421 }
  - { file: lib/features/nutrition/providers/diet_plan_provider.dart, method: "savedPlanMatchesFoodType — a stamped plan never reads a food row, so a deleted own food cannot hide a saved plan", line: 47 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged (custom_food_<ms> or custom_food_<cloud id>); the queue is userBox['pending_custom_food_deletes'], entries {id, name, deleted_at_ms}."
sync_methods: [syncCustomItemsNow (fired after a successful delete; drains first, then pushes)]
restore_methods: [_restoreCustomFoods (skips a queued or drained id)]
cloud_table: user_custom_foods
cloud_columns: "DELETE ... WHERE id = <stored uuid> AND user_id = <uid>, select id. No schema change, no migration."
contract_test_path: test/contracts/custom_food_delete_behavioral_test.dart
related_bugs: [d3b7e1, a59977, ac8d4a]
recurrence: >
  Not the same symptom as d3b7e1 (4a: one row identity, a local default over a server column) but
  the same file family and the same writer: 4a made `upsertCustomFood` the ONE writer under ONE
  lock, which is what lets the delete's judge run under that lock. The queue and drain follow the
  exercise-log and template delete queues (`PendingExlogDeletes` with `deleted_at_ms` and the
  sink guards, L1a-2 U4; `PendingTemplateDeletes`). Class 2.44 (an in-flight async op plus an
  account swap writes at the sink) recurs in the drain and the slot.
ist_handling: not_applicable — `deleted_at_ms` is an epoch instant, no date key is read or written.
cross_account_guard: >
  customBox and userBox are per-user. The drain checks `ownerChangedSince` first, again
  immediately before the send (a RETURN) and again after the await; the DELETE carries
  `user_id = <uid>` on top of the table's own-only RLS delete policy; the slot captures the user
  BEFORE the ticket and compares after it; `_onUserChanged` resets the slot and the drained set.
provider_invalidations: "None added: the sheet reads customBox through YourFoodsSection's listener; the food repository reads the box directly."
telemetry_op_types: "delete_custom_food (kNotSweptOpTypes: no sweep re-sends it); custom_food_delete_no_row (LOW event); recordNonFatal reasons nutrition_write_service_delete_custom_food(_remove), nutrition_write_service_settle_custom_food_delete, sync_service_drain_custom_food_delete(_outer)."
forbidden_patterns_checked: >
  No Supabase call from a widget (sheet -> notifier -> writer). No box.clear(). The drain's DELETE
  is allowlisted for Gate G1 (`kSyncWriteAllowlist`). The switch is opt-out (the old unserialised
  `_syncCustomItems` body is reachable). No migration, no Edge Function, no live write. The
  derived data-deleting scan covers `supabase/functions` only, so a Dart `.delete()` does not
  make the commit catastrophic (read at test/contracts/blast_radius_data_deleting_paths_catastrophic_test.dart).
proposed_fix: >
  `NutritionWriteService.deleteCustomFood(id)` under the custom-food lock: collect every key
  whose shown id is `id`, take the cloud id from the STORED rows only (a key-suffix or
  millisecond id is never sent: a DELETE of a non-uuid raises 22P02), queue
  `{id, name, deleted_at_ms}` FIRST (the time read inside the lock), then remove every key; a
  throwing removal cancels the entry by id and returns fail. The drain is the first step of the
  single-flight `_syncCustomItems`: per entry it asks `settleQueuedCustomFoodDelete` (under the
  writer's lock; a key `custom_food_<digits>` with digits >= `deleted_at_ms` is a re-create and
  cancels the entry, every other key is a remainder and is removed), then re-checks
  synchronously (owner, entry still queued, no key holds the id), sends the DELETE under a 20 s
  bound, re-checks after the await, adds the id to the in-memory drained set BEFORE removing the
  entry (a restore must never see an empty queue and an empty set), removes by (id, time). Create
  and edit cancel a queued entry (and clear the drained mark) before their put, behind the
  duplicate and not_found refusals; `cancelFor` does not swallow its error. The restore skips a
  queued id (queue read once after the rows are in hand) and a drained id (per row). The sheet
  offers DELETE FOOD in edit mode with one neutral confirm copy.
regression_test_planned: >
  test/contracts/custom_food_delete_behavioral_test.dart (real Hive: the queue, the writer, the
  create / edit cancel, the settle by key),
  test/sync/custom_food_delete_sync_test.dart (the drain, the checks around the send, the slot,
  the restore, against the paging stub),
  test/widgets/custom_food_delete_sheet_test.dart,
  test/nutrition/diet_plan_deleted_custom_food_test.dart (a saved plan holding a deleted own
  food). Existing tests extended: the blast-radius engine test (the new queue file, the rewritten
  declined reason of the write service), the retry-controller forcing test (delete_custom_food).
  MUTATION PROOF: 76 mutants (66 first, 10 after the B-pass) (harness `mutate_cfd.py` in the session scratchpad), each applied once
  with the match count checked to be exactly 1, run against the test files that can see it, the
  eight lib files checksummed before and verified byte-identical after. First run: 63 red, 3
  survivors, each a real gap in the tests and fixed: S26 (the settle not bounded) survived because
  the "parked writer" tests held the live user at null through `quiet()` for the whole park, so the
  drain returned before it reached the settle (the test passed for the wrong reason; the same fix
  makes the settle-without-lock mutant D2 red in the sync test too); S11 (no owner guard after the
  DELETE's await) had no test, a test now switches the account inside the await; S18 (a failed
  DELETE propagating out of the loop) was absorbed by the outer catch, the test now asserts both
  failing entries were attempted. Re-run of those three plus D2: red. Final of the first 66: 66 red,
  every failure a real assertion, lib files byte-identical. Covered: queue order (D1), settle
  lock and key rules (D2 to D6), create / edit cancel and its placement (D7 to D9, D20), failed
  removal (D10, D11, D21), lock (D12), refusals and ids (D14 to D16), switch (D19, F1, F2, S25,
  S28, W2), queue rules (Q1 to Q7), slot, release, user capture and report (S1 to S5, S23, S24),
  request bounds (S6, S7, S26), drained order and sink guards (S8 to S11), pre-send checks (S12
  to S14), wire shape (S15, S16), poison entry (S17), failure handling (S18, S19, S27), restore
  skips (S20 to S22), sheet (W1 to W7), saved plan (P1, P2). Equivalent by construction: the
  owner check at the very top of the drain (the pass read the user just before it) and the
  remove-by-pair against a remove-by-id once the sink guard has run (one entry per id by add's
  no-op; the pair is pinned at queue level, Q3).
  B-PASS FOLD (two fresh Sonnet seats on PR 416, no P0/P1): real findings folded, each with its own
  mutant. Every request is now ALSO aborted at the SDK level (`.retry(enabled: false,
  requestTimeout: t)`; N1), so a late landing is narrowed to a request already on the wire, not
  eliminated; the first settle timeout ends the pass's drain (N2); an owner check at the top of
  each entry (N3, reached through a FAILED send, the only path to the loop top with the owner
  changed); one shared rule `shownCustomFoodId` (stored id, else key suffix) for the writer, the
  settle, the drain and the delete (N4, N9, N10); an edit cancels before its put (N5); a failing
  queue step fails the delete with every key intact (N6); the `_onUserChanged` resets sit before
  every statement that may throw (N7, source-order pin); Save is dead while a delete is in flight
  (N8). Create and edit now FAIL when the user box is unreadable (cancelFor does not swallow).
  Seat B's P3-1 (a stale fingerprint after a re-create) was disproved: `_projectCustomFood`
  includes `created_at` and a re-create mints a fresh one. Ten new mutants N1 to N10: first run 8
  red, 2 survivors (N3, N9), both test gaps (the N3 test returned at the pre-send check before
  the loop top; no test had an id-less row), fixed; re-run red. Total 76 mutants, 76 red, lib
  files byte-identical.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "writer, settle, queue, drain, slot, restore skip, notifier, sheet; whole-project analyze and the targeted tests green." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive tests: queue-first order, several keys of one id, a failed removal, the settle by key, a crash remainder in both key shapes." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Live 2026-12-03 (read by the author after plan round 1): the DELETE privilege on user_custom_foods is granted to authenticated; no foreign key references the table (community_reviews.item_id is a plain uuid), so a delete is never blocked and votes survive it. No schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03: 2 rows (1 submitted, 0 approved)." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "pg_policies on user_custom_foods read 2026-12-03: user_custom_foods_delete_own (auth.uid() = user_id), insert, select and update own; the drain adds .eq('user_id', uid) on top." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The drain's request is asserted on the wire against the paging stub: DELETE with id=eq.<uuid>, user_id=eq.<uid>, select=id; a zero-row answer logs the LOW event; a failed or timed-out DELETE keeps the entry." }
impact_analysis: >
  Stated imperfections, each with an OI row (CLAUDE.md 4.2). (1) No cross-device delete: there is
  no tombstone column, so a second device that still holds the food re-pushes it when its
  fingerprint changes and this device's next restore brings it back (OI-580, founder's product
  call with OI-579). (2) An undrained delete is lost at sign-out (OI-253, open). (3) Votes survive
  a delete and a same-name re-create inherits them (same v5 id; OI-581). (4) A failed delete is
  retried only at the next relaunch or custom write, not on reconnect; a late-landing timed-out
  request (narrowed by the SDK-level abort, not eliminated) can bring a cloud row back or lose a re-created food's cloud row; a create or edit
  whose cancel succeeded but whose put then threw has cancelled a delete the user made; a dead
  network holds the slot up to N x 20 s (OI-582, blocked on the founder). (5) The switch removal
  is OI-583. Device check added to the programme's end list: delete a custom food, close and
  reopen the app, the food is gone from Your foods and the Search tab, and the cloud row is gone
  after a relaunch.
---

# Delete a custom food (programme step 4b)

## Writer / reader map

See the front matter. Before: nothing deleted a custom food. After: one writer for create, edit
and delete under one lock; the cloud delete queued first and drained by the sync engine; the
restore and the create / edit consult the queue.

## Why the drain does not judge a half-done delete itself

The writer queues the delete BEFORE it removes the keys (a crash between the two must not lose
the delete), so for a moment the entry exists while the original keys are still there. The same
state is what a create leaves behind in the instant between its put and its cancel. A drain that
read "entry present and a key present" had to guess which it was, and either guess loses data:
calling it a re-create drops the entry of a half-done delete; calling it a remainder deletes a food
the user just made again. So the judge runs under the WRITER's lock, where neither can be
in flight, and decides by the KEY alone (a writer-minted `custom_food_<digits>` is a re-create
when its digits are not below the entry's time; every other key is a remainder). Comparing the
rows' `created_at` instead was rejected in plan round 2: a local-time string against a UTC one
(a restored row's `+00:00`) are two clocks.

## What the first test of the lock could not see

The first "parked writer" tests used a helper that holds the live user at null until the delete
returns, which is the whole park: the drain returned before it reached the settle, so the tests
passed whether or not the settle took the lock. The mutation run found it (S26, and the same
fixture behind D2). The tests now start the delete directly.
