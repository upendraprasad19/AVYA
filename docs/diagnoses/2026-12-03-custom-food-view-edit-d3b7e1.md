---
bug_id: d3b7e1
date: 2026-12-03
batch: custom-food-manage
tier: m_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 4a (OI-558 item 1: view and edit a custom food). A custom food could be
  created but never opened again: the chip in the Nutrition tab's "Your foods" section opened
  a blank sheet, so the only way to correct a wrong number was to re-create the food under a
  new name. Building the edit exposed four defects the old create path hid. (1) The id of a
  food is a v5 of its NAME, so a rename that keeps the id (the stable cloud identity) makes a
  later create of the old name collide with it; the repository collapses the keys of one id to
  the newest row, so one food hid the other. (2) The push projection sent the local default
  `approved: false` for every changed row; an edit makes a row reachable again and would have
  overwritten a cloud `approved: true` (the cloud trigger `trg_auto_approve_community` owns that
  transition). (3) `_restoreCustomFoods` wrote a restored row under `custom_food_<cloud id>`
  with no `type`; the coach snapshot reader `_readCustomExercises` walks the whole customBox and
  accepts a row whose `type` is null, so the coach was told a restored food was a custom
  EXERCISE. (4) The restore matched held rows by NAME only, so a food renamed locally and not
  yet pushed was written a second time under the same id by its old-name cloud row.
concept: >
  Bug class 2.183: a second writer of ONE row identity (create and edit must share one writer,
  one lock and one id rule), and a local default pushed over a server-owned column. Fix pattern
  in `.claude/skills/debugging/bug-classes.md`.
sot_registry_entry: >
  custom_food_mutations (extended: the one writer is now NutritionWriteService.upsertCustomFood;
  behavioral_test_path set, presence_only dropped; cloud column list corrected).
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "upsertCustomFood / _upsertCustomFoodLocked — the ONE writer of a custom food (create AND edit), under one lock; the only place that puts a custom_food_* key by hand", line: 1077 }
  - { file: lib/core/services/custom_food_rules.dart, method: "pure rules: mintCustomFoodId, customFoodNameKey, storedUuidOf, submittedAfterEdit, customFoodContentChanged, customFoodStdFields", line: 1 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomFood (never approved:false) and _restoreCustomFoods (skip a held id, stamp type food)", line: 285 }
  - { file: lib/core/services/sync_flags.dart, method: "customFoodEditSyncEnabled — opt-out switch disable_custom_food_edit_sync (debug builds only, OI-95)", line: 168 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method: "_ownFoods — selects by key prefix, injects id from the key suffix, collapses the keys of one id by newest created_at (later key on a tie)", line: 69 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_readCustomExercises — now skips custom_food_ keys", line: 722 }
  - { file: lib/features/nutrition/widgets/your_foods_section.dart, method: "the chip opens the sheet with the food (existing:)", line: 133 }
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method: "edit mode: prefilled, saves through editCustomFood, shows the review notice", line: 15 }
hive_key_prefix: custom_food_
hive_key_formula: "custom_food_<ms> (made here) or custom_food_<cloud id> (restored); the edit writes the sorted-last key among the keys holding the id and removes the others."
sync_methods: [syncCustomItemsNow (fired after a successful write)]
restore_methods: [_restoreCustomFoods]
cloud_table: user_custom_foods
cloud_columns: "id, user_id, name, *_per_100g, standard_serving_*, submitted_to_db, approved, created_at; no schema change. approved is sent only when true."
contract_test_path: test/contracts/custom_food_edit_behavioral_test.dart
related_bugs: [a59977, ac8d4a, d5c2e8, f2a6c8]
recurrence: >
  Not the same symptom as a59977 / ac8d4a (class 2.182, a device-wide box holds an account's
  row), but the same file family and the same seam: a59977 made addCustomFood stop writing
  foodBox, this batch moves it into one writer. f2a6c8 (one name once, trimmed and lower-cased)
  is applied to foods. d5c2e8 (a custom row restored without its type) is the exercise twin of
  defect (3). Class 2.1 (writer/reader drift) in its restore-shape form.
ist_handling: not_applicable — created_at is an instant (ISO string), no date key read or written.
cross_account_guard: >
  customBox is per-user (wrapUserScopedBox); the writer reads the user id from the session and
  takes the row id only from the stored row. Nothing is written to the device-wide foodBox.
provider_invalidations: "The notifier refreshes the custom-food list after the write, as addCustomFood did."
telemetry_op_types: "recordNonFatal reason nutrition_write_service_upsert_custom_food; the push keeps upsert_custom_food."
forbidden_patterns_checked: >
  No new Supabase call from a widget; the sheet goes through the notifier then the write
  service. No box.clear(). The switch is opt-out (old push body and old restore reachable).
  No migration, no Edge Function, no live write.
proposed_fix: >
  One writer. `NutritionWriteService.upsertCustomFood` (id null = create, id given = edit) under
  one lock for every custom-food write; create refuses a held name (`duplicate_name`) and mints
  the v5 id unless a food holds it under another name (then a random v4); edit takes the id
  only from the STORED row (an id-less row mints one with the same held-id check), writes the
  sorted-last key with the winner's `created_at`, then removes the other keys of the id; a
  rename keeps the id; `submitted_to_db` follows `submittedAfterEdit` (a content edit of a
  submitted, not-approved food withdraws it from the review queue; the toggle can turn it on).
  `_projectCustomFood` sends `approved` only when true; `_restoreCustomFoods` skips a held id
  (including the id the repository injects for an id-less row) and stamps `type: 'food'`;
  the coach snapshot reader skips `custom_food_` keys. The sheet opens prefilled from the chip
  with a notice when the edit withdraws a review. Switch `disable_custom_food_edit_sync` returns
  the old projection and restore (removal: OI-578).
regression_test_planned: >
  test/contracts/custom_food_edit_behavioral_test.dart (real Hive, the real writer and the real
  repository: create, edit, rename keeps id, held-id mint, id-less row, several keys of one id,
  duplicate names, share rule, the lock including the mid-edit window, the pure rules),
  test/sync/custom_food_edit_sync_test.dart (projection and restore against the paging stub),
  test/contracts/coach_snapshot_custom_food_not_exercise_test.dart,
  test/widgets/custom_food_edit_sheet_test.dart; five source-grep tests repointed (never loosened):
  nutrition_redesign_sync_test, sync_gap_test, custom_food_mutations_writer_to_reader_test,
  your_foods_section_test.
  MUTATION PROOF: 30 mutants (harness `mutate_cfe.py` in the session scratchpad), each applied
  once with the match count checked to be exactly 1, run against the test files that can see it,
  the eight lib files checksummed before and verified byte-identical after. First run: 28 red,
  2 survivors, both real gaps in the tests and fixed: C13 (no lock) survived because the first
  race test (create racing a rename into the same name) has no window in the writer (the read
  and the put are in one synchronous stretch), so a test was added for the window that does
  exist, a rename of a food held under two keys racing a create of its OLD name (without the
  lock the create reads the box between the new row's put and the other key's delete and is
  refused); C18 (the id the repository injects for an id-less row not counted in the restore)
  survived because the same-key overwrite left the key list unchanged, so the test now asserts
  the local row's name survives. Re-run of both: red. Final: 30 mutants, 30 red, every failure
  a real assertion, lib files byte-identical after. Covered: id rule (C1, C2, C3, C14), key
  choice and cleanup (C4, C5, C26), derived fields (C6, C7), duplicate checks (C8, C9, C27),
  share rule (C10, C11, C12), lock (C13), projection (C15, C16), restore (C17, C18, C19, C20,
  C21), coach reader (C22, C23), UI (C24, C25), sync fan-out (C28, C29), id-less edit (C30).
  B-pass fold (two fresh seats, 18 findings, no P0 or P1; `docs/reviews/custom-food-manage-bpass.md`):
  19 more mutants N1-N19 (seat B's proposals and the fold's own code), each applied once with the
  match count checked, the eight lib files checksummed before and after: 20 runs (N4b included),
  20 red, every failure a real assertion, files byte-identical. Covered: prefix widening in the
  writer and the restore (N1, N2), the tie direction (N3), notifier and sheet forwarding of fiber
  and the share flag (N4, N4b), the sheet's retry, toggle, duplicate text and not_found message
  (N5, N6, N7, N19), a non-uuid stored id (N8), an empty created_at (N9), rounding (N10), an
  unreadable switch box (N11), the success gate of the sync (N12, source pin), the empty name
  (N13), the nameless sibling (N14), the null serving columns (N15, N16), the stale-key delete
  (N17, source pin: Hive cannot be made to throw on delete in a test), the backfill's key-prefix
  classification (N18, source pin: the private backfill is not reachable without a full
  checkAndSync). The two source pins are presence-only and say so in their test names.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "one writer, pure rules, projection, restore, coach reader, sheet and chip; targeted tests green." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real-Hive tests: the edit key choice, key cleanup, an id-less row, a restored row with no type." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Live 2026-12-03: user_custom_foods has the unique index uniq_user_custom_foods_user_name (user_id, lower(name)), no deleted_at or updated_at, update policy user_custom_foods_update_own with no column restriction, trigger trg_auto_approve_community owns approved. No schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03: 2 rows, 0 whose id differs from the client's v5 formula." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "Own-only select and update (live pg_policies); the edit's upsert is the caller's own row." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Projection and restore tested against the paging stub: the body of an edit carries the same id, never approved false; a rename's second pass after a 23505 succeeds." }
impact_analysis: >
  Stated imperfections. (1) Every custom food's fingerprint changes once (approved false is no
  longer in the body), so each row is re-pushed once, idempotently. (2) A rename followed at
  once by a create of the old name can hit 23505 until the rename is pushed; the retry is the
  next sync pass (tested). (3) A name held in the cloud by another device cannot be seen by the
  sheet, so a rename into it fails every pass until the user changes the name. (4) The switch
  re-opens defects (2) to (4) until OI-578 removes it. (5) Delete (step 4b, OI-577) is not
  here. (6) A device that holds a food never adopts another device's rename or edit on restore
  (the old restore overwrote it, and also overwrote an unpushed local edit, defect (4)); the
  push is a whole-row upsert, so the older copy can later overwrite the newer one: OI-579
  (founder's product call, with the delete/tombstone design). (7) Names that differ only in
  Unicode whitespace or in how Dart and Postgres lower-case a letter (a non-breaking space,
  the dotted capital I) can disagree between the writer's duplicate check and the cloud's
  unique index; the cloud then answers 23505 on every pass until the name changes. (8) A food
  whose stored row had no `created_at` is stamped `now` by its first edit, so it moves to the
  top of Your foods (cosmetic). Device check added to the programme's end list: tap a custom food, the prefilled sheet
  opens, a changed calorie value survives an app restart and Search shows the new value.
---

# View and edit a custom food (programme step 4a)

## Writer / reader map

See the front matter. Before: the provider's `addCustomFood` and the restore wrote a custom
food, and nothing could edit. After: one writer for create and edit, one lock, one id rule; the
push and restore share one row shape (`type: 'food'`); every reader selects by the
`custom_food_` prefix.

## Why one lock, and why a first test could not see it

The writer's read of the box and its first `put` sit in one synchronous stretch, so two
concurrent creates cannot interleave there. The window that exists is inside an edit of a food
held under several keys: the new row is put, then the old keys are deleted, with an await
between. A create of the old name started in that window read a leftover key and was refused.
The mutation run found the first race test did not cover this (C13 survived); the added test
does.

## The id rule

v5 of `<user>|food|<lower(name)>` on create; a rename keeps the id; if the v5 is held by a food
of another name the new food takes a random v4. The edit takes the id only from the stored row;
the repository's injected key-suffix id (shown for an id-less row) is never written as an id.
