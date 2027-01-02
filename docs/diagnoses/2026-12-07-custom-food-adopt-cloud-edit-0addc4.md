---
bug_id: 0addc4
date: 2026-12-07
batch: oi-579-adopt-cloud-edit
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  OI-579 (founder decision 2026-12-06: a device that holds a custom food adopts a newer cloud edit on restore, never over an edit it has not pushed).
  Since step 4a (d3b7e1) a food can be edited and renamed, but `_restoreCustomFoods` skipped a cloud row whose id ANY local key held, so a second
  device never learned the edit; the push is a whole-row upsert, so device 1, still holding "Dal", that edited the calories later pushed "Dal" over
  device 2's rename "Dal Fry" without a message (a lost update). Writer: `lib/core/services/sync/sync_community.dart` `_restoreCustomFoods` (the
  held-id skip) and `_projectCustomFood` (the whole-row push). Reader: `FoodRepository._ownFoods` (`lib/shared/repositories/food_repository.dart:69`),
  the Search tab, the sheet, the coach snapshot.
concept: >
  Writer/reader drift between two devices' copies of one row (bug class 2.1 family) and a lost update under last-writer-wins; the new class is 2.195. Fix shape: a device
  adopts only when it can prove it holds no unpushed edit (its stored last-confirmed fingerprint still equals the local row's projection) and
  that the cloud content really differs; "the cloud moved" is decided by normalised CONTENT, never by comparing fingerprints (the cloud and the
  writer format `created_at`, nulls and numbers differently, so two fingerprints of one unchanged food always differ).
sot_registry_entry: custom_food_mutations
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "adoptCloudFoodEdits: under _withCustomFoodLock, per food id over ALL its keys, one putAll, records the written row's fingerprint through the sync layer's closure", line: 1642 }
  - { file: lib/core/services/sync/sync_community.dart, method: "_restoreCustomFoods: reads the baseline (_readAdoptBaseline) BEFORE the fetch, hands the rows to the writer inside the one request bound, records a first-time restored row as confirmed (put-if-absent)", line: 629 }
  - { file: lib/core/services/sync_service.dart, method: "_attemptSingleCallRestore reads the baseline before callFunction and passes adoptBaseline to _restoreCustomFoods", line: 2506 }
readers:
  - { file: lib/shared/repositories/food_repository.dart, method_or_widget: "FoodRepository._ownFoods (reads customBox on every call, caches nothing: an adopted row shows at the next read)", line: 69 }
  - { file: lib/core/services/sync/sync_skip_index.dart, method_or_widget: "SyncSkipIndex.readIndex / recordConfirmedAll (the stored fingerprint the adoption rule and the push both use)", line: 407 }
hive_key_prefix: custom_food_
hive_key_formula: "unchanged ('custom_food_<ms>' from the writer, 'custom_food_<cloud id>' from the restore); the adoption rewrites the SAME keys and never mints one."
sync_methods: [syncCustomItemsNow, pushCustomItemsForSyncDomain, _projectCustomFood]
restore_methods: [_restoreCustomFoods, restoreCustomItemsForSyncDomain, restoreFromCloudForUser (single-call, pre-fetched rows)]
cloud_table: user_custom_foods
cloud_columns: "none added; the adoption only READS the rows the restore already fetched."
contract_test_path: test/sync/custom_food_adopt_edit_test.dart
related_bugs: [d3b7e1, a2d7c5, 6a7e2c, 7d3f9a, b3c7d4]
recurrence: >
  Not a recurrence of a fixed bug: the gap was named by the step 4a B-pass (finding 8) and left open by founder scheduling until 2026-12-06. Same
  family as the step 4c adoption (a2d7c5: `adoptCloudApprovedFoods`, the restore handing a cloud value to a HELD id under the writer's lock), whose
  skeleton it reuses. The "fingerprints of one unchanged row differ between the device and the cloud" trap is new and is stated in the plan.
ist_handling: not_applicable - no date key is read or written; created_at and updated_at are never written by the adoption.
cross_account_guard: >
  `adoptCloudFoodEdits` re-checks `SyncService.ownerChangedSince` AND the Hive owner INSIDE the lock (the call can run late after the request bound), each
  with its own test (T7); the two index recordings are guarded by `ownerChangedNow: () => ownerChangedSince(userId)` (`recordConfirmedAll`), pinned by presence in `custom_food_lock_restore_arms_test.dart` (a mid-call account swap cannot be driven from a test).
provider_invalidations: >
  The adoption calls `_invalidateNutritionProviders()` after a write (a late run after the request bound cannot rely on `restoreCompletedTick`);
  `FoodRepository._ownFoods` reads the box per call.
telemetry_op_types: "nutrition_write_service_adopt_cloud_food_edits (non-fatal, never throws)."
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget; no new box, key, column, migration or Edge Function; no second writer of a custom_food_ key outside the
  lock; the adoption is never called from the drain or settle; `NutritionWriteService` imports no sync internals (the index is reached through three
  closures the restore passes); the cloud is never written by the adoption; no live action.
proposed_fix: >
  Plan `docs/plans/custom-food-adopt-cloud-edit.md` v3 (two review rounds, four fresh seats: round 1 found three P1, round 2 one P2 and one test-seam P1).
  The restore reads, BEFORE the fetch, per food id the stored last-confirmed fingerprint and the edit stamp (the sorted `updated_at` of its keys).
  Inside the writer lock `shouldAdoptCloudFood` adopts only when the stored fingerprint still equals that baseline (no push confirmed since), the stamp
  still equals it (no edit at all since, an edit-then-revert included), every local key of the id still projects to the stored fingerprint (no unpushed
  edit) and `customFoodContentDiffers` is true (normalised content). The keys of an id go in one `putAll`, never `approved`, `created_at`,
  `updated_at`, `id`, `type` or a local-only key; the fingerprint of the WRITTEN local row is recorded (so the next push skips it). A row the restore
  writes for the first time is recorded the same way, put-if-absent, so a freshly restored device can adopt before its first push. Skipped: a queued
  or drained delete id, an empty cloud name, a name another food of a different id holds, a foreign owner, either switch engaged, the customItem
  hash-skip kill switch for the recording. Switch `disable_custom_food_adopt_edit` (read in exactly two places, removal OI-640).
regression_test_planned: >
  `test/sync/custom_food_adopt_edit_test.dart` (30 tests over the real-Hive harness, the cloud row built from a REAL push's payload in PostgREST format;
  the stub gained a held GET), `test/contracts/custom_food_adopt_edit_rules_test.dart` (17: the truth table of `shouldAdoptCloudFood` over its six inputs,
  `normalizedCustomFoodContent`, `adoptedCustomFoodRow`, `customFoodEditStamp`), `test/contracts/custom_food_adopt_edit_switch_reads_test.dart` (2: the
  read counts). The repointed pin `custom_food_lock_restore_arms_test.dart` keeps the one-call-after-`rows` shape for the new wrapper.
  MUTATION PROOF (self-attested; runner in the session scratchpad, a copy of the worktree, never the shared tree; each mutant applied once with its match
  count asserted and the files restored): 32 mutants of the author's set, all red on the final tests (26 from the build, 6 more after the B-pass survivors: the record before the putAll, the invalidation dropped, a value key dropped from the list, each record's owner guard, the edit-sync term of the first-time record; the two B-pass seats ran 9 and 51 mutants of their own, the survivors that were not equivalent became T19, T20 and the list pin): the unpushed-edit check dropped, the raw fingerprint used for "differs",
  the stamp check dropped, `storedFp == baselineFp` dropped, the baseline read after the fetch, a null baseline adopted, per-key instead of per-id, the cloud
  text recorded instead of the local row, the record skipped, no owner check (each of the two), a queued or drained id adopted, the one-name rule ignored,
  `approved` or `created_at` written, `updated_at` bumped, the row replaced whole, a cloud null keeping the old value, either switch ignored, the first-time
  record skipped or overwriting an existing entry, the kill switch ignored (each of the two recordings), the lock removed. Three first-run survivors were
  fixed: `storedFp == baselineFp` was masked by the stamp (T10a added: an edit made BEFORE the restore, pushed during the fetch), the kill switch on the
  adoption path (T14d), and an "edit queued before the adoption" case (T6c) for the lock.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "custom_food_rules.dart (pure rules), nutrition_write_service.dart (adoptCloudFoodEdits), sync_community.dart, sync_service.dart, sync_flags.dart; flutter analyze --no-fatal-infos clean of errors and warnings." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "T1/T8/T14 read the real customBox after each step; the keys, id, type, created_at, updated_at and a local-only key are unchanged; the index entry is read back." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "T13 (the Done-when): device 2's rename reaches device 1, device 1's later edit goes out on the wire with the adopted name (the stub server's recorded POST body)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no migration; user_custom_foods columns are only read." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed or deployed." }
impact_analysis: >
  Stated limits (plan section 2.9): (a) two devices that both edit one food before syncing: the one that pushes second wins, as today; (b) a device with no
  stored fingerprint (sync-epoch clear, hash-skip kill switch) adopts nothing and its next full push can overwrite another device's edit, as today;
  (c) a food another device DELETED is not removed here (OI-580); (d) a push pass already running when an adoption lands compares against its own
  snapshot and can push content equal to the cloud, overwriting a THIRD device's edit made in that window (the restore is not inside the push slot: taking
  it would stall behind a long pass and risks a deadlock across the restore callers); (e) a rename onto a name another food holds waits for the next
  restore, a true name swap never adopts; (f) an id with two keys of different content, or only of a different `created_at` (the fingerprint holds it), is never adopted (the push already alternates fingerprints on such an id); (g) the `putAll` of the adopted rows and the recording of their fingerprint are two writes: a kill between them leaves the adopted content with the old stored fingerprint, so the next push sends the adopted content back, which equals what the cloud held at fetch time (recording first would be worse: an unpushed old row would look pushed; one write is impossible because the index key literal must stay in `sync_skip_index.dart`, gate G1); (h) the adoption writes a `weight_unit` key and present nulls even with the debug-only switches `disable_custom_food_unit` or `disable_custom_food_unknown_values` engaged; (i) with the adopt switch engaged the restore still reads the baseline and takes the writer lock for a no-op call: the outcome is the old restore's, the timing is not byte for byte. It reaches users with the next APK; the device
  check (founder) is: edit a food on phone A, open phone B, see the edit after the next sync, then edit it on B and confirm A's earlier edit is kept.
---

# A device that holds a custom food adopts another device's newer edit (OI-579)

## Writer / reader map

See the front matter. Before: `_restoreCustomFoods` skipped a held id (`existingIds.contains(id)`), the push sent the whole row. After: the restore also
hands the rows to `adoptCloudFoodEdits`, which decides per food id.

## Why this shape (what the plan review found)

The first draft compared the stored (last pushed) fingerprint with a fingerprint of the cloud row to decide "another device edited". That is false for
every food created on a device: the writer stores `created_at` as local time with no offset, PostgREST returns `+00:00`, the cloud returns a null for each
unknown column where a legacy local row has no key, and whole numbers come back as doubles. Every held food would have been "adopted" once with no edit
anywhere. The stored fingerprint is therefore used ONLY to prove "no unpushed edit", and the cloud difference is decided by normalised content. Round 1 also
found the restore-versus-push race (the cloud read is older than a push confirmed before the lock; the fix is to read the baseline BEFORE the fetch) and
that no caller pushes before a restore (so the whole protection is the local-equals-stored test). Round 2 found the edit-then-revert hole (a revert returns
the stored fingerprint to its old value; the stamp does not move back) and that the single-call restore cannot be driven end to end in a test (a
`@visibleForTesting` forwarder carries the rows-plus-baseline contract; the wiring order is a source pin).

## Review fold (B-pass on `8d6ed687c`, `docs/reviews/oi-579-adopt-cloud-edit-bpass.md`)

Two fresh seats, no P0 or P1. Folded: the record-before-putAll ordering (T19), the provider invalidation (wake counter in T1/T1b), the nine value keys (exact-list pin and a loop over all nine), both owner guards (presence pin), the edit-sync term of the first-time record (T20), a duplicate `readers:` key in the registry (merged), the registry ranges after a 3-line comment, the false comment about the shared stall budget (T18 drives the late run), the T8b claim, test counts. Accepted with a reason: a true name swap and a multi-key id with different `created_at` never adopt, the `putAll` and the record are two writes, the debug-only switches, the engaged-switch timing (impact_analysis e to i).

## Evidence

- `flutter test` of the three new files green; the lock and edit-sync suites (`custom_food_lock_*`, `custom_food_edit_sync_test.dart`) green.
- Mutation proof above (32 mutants, all red; one equivalent-by-design note: the stamp makes `storedFp == baselineFp` redundant for an edit made AFTER the
  baseline, T10a covers the edit made BEFORE it).
