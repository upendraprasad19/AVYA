---
bug_id: a2d7c5
date: 2026-12-05
batch: custom-food-lock
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Programme step 4c (OI-588; founder decision 4 of 2026-12-01: "A community-approved food is locked (it is the same
  `user_custom_foods` row other users read)"). A food the community approved could still be edited and deleted on the
  device: the local `approved` is false at create and the cloud `true` never reached a held food (`_restoreCustomFoods`
  skipped a held id), so nothing could refuse the edit; no writer or sheet control read `approved` to refuse anything; and
  the push re-sent whatever local value a row held. The approval itself was unguarded: the live trigger function
  `auto_approve_community_item` set `approved = true` at the 10th approve vote with no test of the food, so a food its
  owner withdrew (an edit sets `submitted_to_db` false), blanked (a null value) or measured in ml was approved by a late vote.
concept: >
  Bug class 2.185 (a server-owned column and the device), second half: 4a stopped the device OVERWRITING the cloud's
  `approved`; 4c is the device never LEARNING it, plus the server approving what it should not.
sot_registry_entry: custom_food_lock
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "_upsertCustomFoodLocked (edit) and _deleteCustomFoodLocked refuse a food whose ANY key holds approved == true with WriteResult.invalid('food_locked'), before every write, cancel and queue add", line: 1297 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "adoptCloudApprovedFoods: the restore's hand-over of the cloud approved, under _withCustomFoodLock, ONLY that field", line: 1576 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_restoreCustomFoods collects {id: cloud approved} from every row in hand before its skips and calls the writer under the request bound", line: 605 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_projectCustomFood omits approved while the lock switch is live (server-owned)", line: 496 }
  - { file: supabase/migrations/201_custom_food_approve_guard_security_definer.sql, method: "auto_approve_community_item: the food UPDATE gains submitted, the four values known and approved IS NOT TRUE (migration 201, applied live 2026-12-05 with the founder's go; the ml term was dropped by step 6e, e6b1f4)", line: 36 }
readers:
  - { file: lib/core/services/custom_food_rules.dart, method_or_widget: "customFoodLocked(row, enabled:): the one pure rule", line: 306 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: "CustomFoodNotifier.isCustomFoodLocked: the sheet's one read of the switch", line: 1385 }
  - { file: lib/features/nutrition/widgets/custom_food_sheet.dart, method_or_widget: "_locked (decided once in initState) and the read-only build; the food_locked copy for a stale open sheet", line: 158 }
  - { file: lib/features/nutrition/widgets/your_foods_section.dart, method_or_widget: "_CustomFoodChip: the APPROVED label (reads the local flag the adoption now keeps true)", line: 124 }
  - { file: supabase/functions/get-community-review-items/index.ts, method_or_widget: "reads the cloud row: submitted_to_db = true AND approved = false of others", line: 78 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged ('custom_food_<ms>' from the writer, 'custom_food_<cloud id>' from the restore); the adoption writes the SAME key with only approved changed."
sync_methods: [syncCustomItemsNow, pushCustomItemsForSyncDomain, _projectCustomFood]
restore_methods: [_restoreCustomFoods, restoreCustomItemsForSyncDomain, restoreFromCloudForUser (single-call, pre-fetched rows)]
cloud_table: user_custom_foods
cloud_columns: "none added; approved is read (restore) and no longer sent (push); the trigger function auto_approve_community_item is replaced by the migration after the founder's go."
contract_test_path: test/contracts/custom_food_lock_behavioral_test.dart
related_bugs: [d3b7e1, b3c7d4, 6a7e2c, 7d3f9a, 8c4f2e]
recurrence: >
  Recurrence of 2.185 (d3b7e1, step 4a): the same server-owned column. 4a's fix (never send `approved: false`) is kept and
  extended (never send it at all while the lock is live). The device-side lock 4a named ("4c owns the lock") is built here.
  Not a recurrence of 2.1 field-name drift: the key name is unchanged, the READER never learned a value the cloud held.
ist_handling: not_applicable — no date key is read or written; created_at and updated_at are untouched by the adoption.
cross_account_guard: >
  The adoption re-checks the account (`SyncService.ownerChangedSince`) AND the Hive owner INSIDE the lock (the call can run
  late: the restore's bound does not cancel a queued body); each check has its own test (the harness makes the two agree).
provider_invalidations: >
  None added: YourFoodsSection listens to customBox, so an adoption refreshes the chip's label; an open sheet holds a snapshot
  and is answered by the writer's food_locked copy.
telemetry_op_types: "nutrition_write_service_adopt_cloud_approved (non-fatal, never throws)."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget (the sheet reads the lock through the notifier); no new box or key; no second
  writer of a custom_food_ key (the adoption goes through the writer's lock); the adoption is never called from the drain or
  settle (both hold the single-flight slot); no live write in the app half (the migration was applied live 2026-12-05 with the
  founder's own go, on its own branch; see LIVE APPLY below).
proposed_fix: >
  App: the writer refuses an edit and a delete of an approved food over ANY key (food_locked), before anything is written;
  the restore hands the cloud approved to the writer (adoptCloudApprovedFoods: under the lock, re-reading inside it, owner
  re-checked inside it, skipping a queued or drained delete id, ONLY approved changes, mirrored both ways, bounded by the
  request timeout); the push never sends approved; the sheet opens an approved food read-only; switch disable_custom_food_lock
  (five reads, count pinned; removal OI-618). Server (migration 201, applied live 2026-12-05): the approval UPDATE gains the server twin of the promotion rule.
regression_test_planned: >
  test/contracts/custom_food_lock_behavioral_test.dart (13 tests), test/sync/custom_food_lock_sync_test.dart (14),
  test/widgets/custom_food_lock_sheet_test.dart (the read-only sheet, the stale-sheet copy for save and delete, the switch),
  test/contracts/custom_food_lock_switch_reads_test.dart (exactly five reads), test/contracts/custom_food_approve_guard_migration_pin_test.dart
  (the whole function text, exactly one of draft and migration), test/sql/custom_food_approve_guard_local.sh (a throwaway
  supabase/postgres container: the live pre-state function, ACL and trigger; the defect reproduced on the OLD function; every
  guard term; the rollback block). Repointed (never loosened): custom_food_unit_behavioral_test (3), custom_food_edit_behavioral_test (1),
  custom_food_values_behavioral_test (1), custom_food_edit_sheet_test (the approved branch now asserts the read-only sheet and
  the vanished-food case moves to a shared food), custom_food_edit_sync_test (the push projection, three tests).
  B-PASS FOLD (2026-12-05): the single-call arm has a labelled presence-only pin (test/contracts/custom_food_lock_restore_arms_test.dart: the call
  sits after the `rows` statement, outside any branch on `preFetched`, before the loop; the caller still passes `preFetched`); the equal-value
  skip is pinned by a Hive `watch()` that must stay silent; the delete-switch gate inside the adoption by a test with the switch engaged; the
  rehearsal gained SCOPING cases (a valid bystander food and a second exercise stay unapproved), a reject-vote case (a reject on a re-shared
  food with 10 approve rows approves nothing), a 9-rejects-plus-1-approve case (only approve rows count) and the live ACL literal; the pin test
  compares the WHOLE normalised text (every other line is a comment), so an appended GRANT fails it; a locked field keeps a legible hint
  (textDim, not the disabled grey), the unit toggle is announced as disabled, the locked sheet is laid out at 320 px with no overflow, the
  stale docstring of _confirmAndDelete is reworded. New mutants (all red after the fold): SQL m4 and m4b (id unscoped, exercise and food),
  m6 (every vote counted), m7 (a reject vote approves), m1 (submitted IS NOT FALSE), m3 (> 10): m4, m4b, m6 and m7 SURVIVED the first
  rehearsal (seat 2); Dart X1 (adoption only on the legacy arm), X2 (equal-value skip removed), X3 (queue always read), X4 and X4b (locked
  hint grey: X4 survived until the text-field assertion was added), X5 (toggle semantics). Equivalent mutants named by the seats and not
  claimed: m10 (count not scoped by item_type: needs a uuid collision across item types), m11 (approved IS NOT TRUE dropped: an already-true
  row becomes a no-op update; the NULL case is pinned by its own term).
  MUTATION PROOF (SELF-ATTESTED; helper scripts in the session scratchpad): 34 Dart mutants and 8 SQL mutants, each applied once, the
  match count confirmed, the file restored from a backup copy after each run. Writer: refusal after the queued-delete cancel,
  refusal on one key only, refusal after the duplicate-name loop, delete refusal removed, the switch ignored by the edit and by the
  delete, the rule true for a null approved and for a submitted food. Adoption: collected only for unheld rows, true-only (no
  lowering), a missing key read as false, updated_at bumped, type touched, stop at the first key, NO LOCK (this one SURVIVED the first
  suite: the only parked writer was a delete of the SAME id, whose queued id the adoption skips anyway; a test parking a delete of
  ANOTHER food now kills it), a queued id and a drained id adopted, each owner check removed alone (they needed separate tests: the
  harness makes the account and the Hive owner agree), the switch ignored, the restore's timeout removed. Push: still sending
  approved, the lock term ignoring its switch. Notifier ignoring the switch. Sheet: lock ignored, the text fields live, the number
  fields live, the unit toggle live, Save instead of Close, Delete shown, the help text and Estimate shown, the save path and the
  delete path without the food_locked arm (U7 was NOT APPLIED the first time: its match string had the wrong indentation, redone),
  the share switch shown (needed an approved-but-unsubmitted fixture: an approved food is normally submitted too, which hides the
  switch anyway). SQL: each of submitted_to_db, the four NOT NULL terms, the ml term and IS NOT TRUE dropped, and SECURITY DEFINER
  dropped: every one reddens the rehearsal. The two pin tests were each mutated once (a WHERE term dropped; a sixth switch read).
  ROUND 3 (SQL seat, docs/reviews/custom-food-approve-guard-draft-sql-seat.md, 2026-12-05): 0 P0, 0 P1, 4 P2, 3 P3. Two cases and a
  fixture column added to the rehearsal (known-zero food, known-0-fat food, a nullable reviewer_id with ten NULL-reviewer approve rows).
  Three new SQL mutants, each applied once (match count 1): fat `> 0` (reddens 2 cases), calories `> 0` (reddens 1), the vote count
  restricted to non-null reviewers (reddens 1). Baseline after the fold: 42 cases, 0 fails. Lesson: a fixture whose every value is
  positive cannot see a `> 0` guard, and a fixture column stricter than live hides the deleted-account vote. Stated, not changed:
  dropping `approved IS NOT TRUE` is invisible to behavioural cases (a re-set is suppressed), only the pin test sees it.
  LIVE APPLY (2026-12-05 21:17 IST, the founder's explicit go): migration 201 reserved with mint_migration.sh (live list_migrations read first: 200 is the
  newest, no unfiled number), the draft copied to supabase/migrations/201_custom_food_approve_guard_security_definer.sql (cmp identical, sha256 c9faef24),
  rehearsed once more on the numbered file (42 cases, 0 fails), applied with ONE apply_migration call (version 20261205154707). Read back live: the
  function text equals the file body, prosecdef true, search_path public, ACL and owner unchanged, trigger enabled and bound. The draft is deleted, the
  rehearsal default and the pin test now read the migration file.
  B-PASS (two fresh Sonnet seats on the staged apply diff, 2026-12-05): 0 P0, 0 P1; folded: the stale EF comment in promote-community-item (comment only,
  deno check clean), the ledger entry indentation, the OI tense, the harness and diagnose wording that still said draft, a false line citation, and the pin
  test's hole (a later DROP FUNCTION plus a bare CREATE FUNCTION passed it: now ANY statement naming the function in a migration outside the five known
  files fails; mutant: a fake 202 migration that drops and re-creates it, applied once, red). Accepted as is: the 'DRAFT until the founder's go' header
  inside the applied file (hash-pinned, byte-identical to what ran live; an applied migration is immutable).
  HERMES (L1, L22, L35 and a security seat, fresh Sonnet seats, 2026-12-05, docs/audit/2026-12-05-hermes-custom-food-approve-guard.md): 0 P0, 0 P1. Real and
  folded: three stale registry ranges of this concept re-cited. Filed: OI-624 (no owner check on votes, update_own lets a reviewer rewrite a vote), and the
  vote-before-push case on OI-621, the queue and NULL cases on OI-619. Already filed: OI-620 (approved is read as promoted, so an approved ml or g food is
  never copied), OI-619. Per-build compatibility (L35): a build before step 4a stores a blank value as a known 0 (approvable), a build from 6a stores null
  and refuses to share it; no build is made worse except for the withdrawn or null-valued food the guard exists to stop. Rollback (L35): the previous text
  restores the body, ACL, owner and search_path; it does not un-approve foods already approved nor re-evaluate foods the new function refused. Deviation: the
  Hermes skill names Opus seats; the founder's standing rule is never Opus, so Sonnet seats ran.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "writer refusal, adoption, push projection, notifier method, read-only sheet; 34 mutants red; the 5 pre-existing test files that asserted the old approved-food edit were repointed (switch engaged for the 4a rule, lock assertions beside them)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "real-Hive tests: a refused edit and delete leave every key byte-identical and the queue untouched; the adoption changes only approved (every other byte equal), on every key of an id, and writes nothing when the value already matches." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read-only SELECTs on dedsavbjuwgarrhphgnl 2026-12-05 (by two plan reviewers and the author): calories, protein, carbs, fat and weight_unit nullable; weight_unit CHECK g/ml/NULL; submitted_to_db and approved nullable booleans default false; UNIQUE (reviewer_id, item_type, item_id) on community_reviews. No column change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-05: 2 user_custom_foods rows, 0 approved, 0 NULL approved; 0 food_database rows with source community. Nothing becomes stuck-locked by shipping the app half first." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "migration 201 applied live 2026-12-05 (MCP apply_migration, version 20261205154707) with the founder's explicit go; backups/applied_migrations.json carries its entry and sha256 in the same commit as the file (dart run scripts/migration_ledger_hash.dart 201 = c9faef24...); read back live after the apply: function text, SECURITY DEFINER, search_path, ACL, owner and the trigger binding as before." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "pg_policies: user_custom_foods has select, insert, update and delete own policies, so an owner PATCH of approved is possible (OI-619, ledgered upstream_blocked); the SECURITY DEFINER trigger function bypasses RLS as before." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "trace: the cloud row {approved: true} -> restore-user-snapshot select * (or the paged read) -> _restoreCustomFoods collects {id: true} -> adoptCloudApprovedFoods under the lock -> the local row approved true -> isCustomFoodLocked -> the sheet opens read-only and upsertCustomFood answers food_locked; the push no longer sends approved, so no fingerprint change and no re-push (pinned)." }
impact_analysis: >
  (1) DELETE IS LOCKED TOO, a founder veto point: an approved food can never be removed from the user's own list and a wrong
  approved food can never be fixed in the app; the only escape is the server (RLS delete_own, an admin, account deletion). Decision 4
  says "locked"; the delete plan had no approved carve-out. (2) ROLLOUT ORDER: the app half does not depend on the migration. Until
  the migration is applied the trigger can still approve a withdrawn food; the lock then arrives at the next restore (every launch).
  Live approved rows today: 0. (3) THE MIGRATION IS CATASTROPHIC BY CONTENT (any migration whose text matches security definer,
  blast_radius_content_rules_lib.dart): it lands on its OWN branch and PR after the apply, with its own plan-review record
  (bpass accepted, hermes accepted), the draft deleted, the rehearsal script's default repointed and the pin test flipped to the migration
  file; a SQL-only B-pass seat reviews the draft before the go is asked. (4) The migration is stricter than the OI first said (submitted, the
  four per-100 g values known, approved IS NOT TRUE; the ml term the first draft carried was dropped by step 6e part 1 before the apply
  (stated on OI-590). (5) ONE-TIME RE-PUSH: dropping approved from the payload changes the fingerprint of a row whose local approved is
  true, so each such row is re-pushed once after the upgrade with content identical to the device copy (live: 0 approved rows). (6) STALE
  SNAPSHOT: a restore that fetched before an approval and applies after a newer one can briefly lower a freshly raised flag; the next
  restore heals it. (7) A device that edited an approved food before the lock reached it keeps its content (the cloud already holds it);
  the adoption changes only approved (pinned). (8) A local id-less row, or a row whose name equals an approved cloud row under another id,
  is not reached by the id match (the restore skips such a cloud row by name too). (9) OI-619 (owner PATCH under RLS) and OI-620 (the
  promotion cron never copies a trigger-approved food) are filed from this step's review. (10) Device check added to the programme's end
  list: an approved food opens read-only on the phone and on the web after a restore. (11) B-PASS (2 seats, no P0 or P1): the window
  between a cloud approval and the next restore lets the device edit and push over the approved row (the server guard is OI-619);
  a SECOND device whose local copy lags can be re-pushed once with stale content after the upgrade (content identical to ITS copy, not to
  the cloud's; live approved rows: 0); a delete queued while the food was unapproved is not stopped by a later approval (the user asked
  first; the drain sends `DELETE ... id AND user_id` with no approved clause); a re-shared food is approved on the votes cast for its OLD
  content and the lock makes that permanent (OI-621, a product decision: the sheet says "Votes already cast stay.").
---

# Lock a community-approved custom food (programme step 4c)

## Writer / reader map

See the front matter. Before: `approved` was written at create (false) and by a whole-row restore of a not-held id; every reader of it
(`submittedAfterEdit`, the chip label, the push) tolerated a stale value, and nothing refused a change. After: the device learns the cloud value
for a held food through the one writer, and a locked food is refused everywhere a user can reach a change.

## Why the push stops sending approved

A local `true` can only come from the cloud once the lock is live, so sending it back changes nothing on the server but re-asserts it on every
push (an admin un-approval would be silently undone by each device that adopted), and an adoption would change the push fingerprint and re-push
the whole row once, over an approved row, with stale content if the device had an unsent edit. Omitting the key removes both.

## The test lesson (the no-lock mutant)

The first adoption test parked a DELETE of the same food to prove the adoption waits for the writer's lock. The no-lock mutant stayed green: the
delete had queued the id, and the adoption skips a queued id, so it did nothing either way. The fix is to park a writer on a different food. A
mutant that survives is a question about the fixture before it is a question about the code.
