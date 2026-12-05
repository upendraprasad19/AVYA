---
bug_id: ac8d4a
date: 2026-12-03
batch: community-pull-own-rows
status: fixed
blast_radius: platform
symptom: >
  OI-568 (programme step 3b), found by step 3's mirror probe (OI-557). The client's
  community pull `SyncService.syncCommunityItems` (called from `checkAndSync` on every
  launch) reads `user_custom_foods` where `approved` and `user_custom_exercises` where
  `approved_for_library` and puts each row into the DEVICE-WIDE `foodBox` / `exerciseBox`
  (`source: 'community'`). Both tables have ONE SELECT policy, own-only
  (`(SELECT auth.uid()) = user_id`, live `pg_policies` 2026-12-03), so the user's JWT can
  read only the user's OWN approved rows: the pull fetched nothing the user did not already
  hold in the per-user `customBox` (restored by `_restoreCustomFoods` / `_restoreCustomExercises`)
  and its only effect was to copy that account's row into a box every account on the device
  reads and sign-out never clears. After step 3 the food copy is invisible (every `foodBox`
  reader ignores an account-owned row); the exercise copy is NOT: account B on the same phone
  or browser can find account A's approved custom exercise (name, equipment, muscles) in the
  exercise library, the swaps and the plan readers of `exerciseBox`.
concept: >
  A device-wide box must not hold an ACCOUNT's row (bug class 2.182, second instance, the
  exercise side). Where the writer can be removed because it never delivered anything, remove
  the writer and delete the rows it wrote, rather than filter 25 direct readers of one shared
  pool.
sot_registry_entry: >
  community_pull_removed (new, with its behavioural test path); food_search_own_foods (its
  "STILL OPEN" prose now points here); community_equipment (the write-normalize seam is
  reachable only behind the switch); the paging entry's cites of the pull and every cite of
  seed_service.dart, sync_flags.dart, exercise_repository.dart and sync_community.dart shifted
  through the `git diff -U0` hunks by script.
writers:
  - { file: lib/core/services/sync/sync_community.dart, method: "syncCommunityItems — the only writer of `source: 'community'` rows into foodBox (put at 505) and exerciseBox (put at 541); now returns first thing unless disable_community_pull_removal is set", line: 462 }
  - { file: lib/core/services/seed_service.dart, method: "_removePulledCommunityCopies (new, top of seedIfNeeded after step 3's _removeOwnFoodCopies) — the one-shot delete of what the pull already copied", line: 453 }
  - { file: lib/core/services/sync_flags.dart, method: "communityPullRemovedEnabled — the opt-out switch read", line: 148 }
readers:
  - { file: lib/shared/repositories/exercise_repository.dart, method: "isAccountOwnedExerciseRow — the exercise-row predicate (source community AND user_id); also getAll / getById / getByExactName and every other exerciseBox reader, which read the box as ONE shared pool (so the writer is removed, no per-reader filter)", line: 26 }
  - { file: lib/shared/repositories/food_repository.dart, method: "isAccountOwnedRow — the food predicate step 3 made the one reader's filter; the new delete reuses it", line: 31 }
  - { file: lib/core/services/swap_service.dart, method: "coachExerciseById / coachExerciseByName — read a community row after a library row and the user's own custom; their community branch is now unreachable after the delete and stays for a rollback", line: 158 }
  - { file: lib/core/services/auto_appended_custom.dart, method: "isLibraryRow — `source != 'community'`; unchanged", line: 46 }
hive_key_prefix: none (foodBox, exerciseBox keyed by cloud id)
hive_key_formula: "foodBox[<cloud id>], exerciseBox[<cloud id>] — unchanged; the delete reads rows by shape, never by key or name."
sync_methods: [syncCommunityItems — no longer runs by default]
restore_methods: none changed.
cloud_table: user_custom_foods, user_custom_exercises
cloud_columns: "id, user_id, name, ..., approved / approved_for_library, created_at; no schema change."
contract_test_path: test/contracts/community_pull_own_rows_behavioral_test.dart
related_bugs: [a59977, e7c4a1]
recurrence: >
  Class 2.182 (a device-wide box holds an ACCOUNT's row), the mirror probe step 3 owed: step 3
  fixed the food side and `addCustomFood`; the pull is the second writer, the exercise leg the
  third. Same copy, a different symptom: `e7c4a1` (the swap took the community copy over the
  user's own custom of the same id) was this copy too. The plan review of step 3 (round 1)
  found the pull; round 2 showed that editing it makes the batch platform tier, so it was
  split out (CLAUDE.md 4.12.1) and is this unit.
ist_handling: not_applicable — no date key is read or written; `last_community_sync` (an instant) is no longer stamped.
cross_account_guard: >
  This is the cross-account fix for the exercise side. After it the pull writes neither box
  (default), the copies already on a device are deleted at the next launch, and the shared
  boxes hold bundled rows (and any `source: community` row with no `user_id`, shared data)
  only. Stated residuals, tracked, none hidden: (1) an OLD-build tab or phone that still
  pulls re-writes a row after the one-shot delete and it is not cleaned (the flag is set;
  exercises have no read filter); (2) `disable_community_pull_removal` (debug builds only,
  OI-95) runs the old pull and re-opens the exercise leak until OI-570 removes it; (3)
  delivery of OTHER users' approved items is OI-96's product decision, not done here. This
  batch does NOT claim "no cross-account copy remains".
provider_invalidations: none added.
telemetry_op_types: >
  recordNonFatal reason seed_service_remove_pulled_community_copies (the delete threw; the
  flag stays unset so the next launch retries). The pull's own failure report
  `sync_community_items` stops being emitted by default (the literal stays in the old body).
forbidden_patterns_checked: >
  No `foodBox.clear()` / `exerciseBox.clear()` (the delete is `deleteAll(keys)` of
  account-owned rows only). The one-shot flag is in `migrationBox` (device-lifetime), not
  `configBox`. No new engine import in `sync_community.dart` (it already used `SyncFlags`).
  The old body is byte-for-byte unchanged under the early return (CLAUDE.md 4.6 step 2).
  No migration, no Edge Function, no policy change, no live write.
proposed_fix: >
  Remove the pull. `SyncService.syncCommunityItems` returns first thing when
  `SyncFlags.communityPullRemovedEnabled` (configBox `disable_community_pull_removal` != true;
  unreadable box = ON): no request, no write, no `last_community_sync` stamp. The old body
  stays behind the switch (OI-570 removes it). `SeedService._removePulledCommunityCopies`
  (called right after `_removeOwnFoodCopies`, before the fast path, so every one of the six
  `seedIfNeeded` callers runs it) deletes, once per device behind
  `migrationBox['community_pulled_copies_removed_v1_done']`, every account-owned `foodBox` row
  (`FoodRepository.isAccountOwnedRow`) and every account-owned `exerciseBox` row
  (`ExerciseRepository.isAccountOwnedExerciseRow`: `source == 'community'` AND `user_id != null`;
  a community row with NO `user_id` is shared data and stays, as four seed tests and step 3's
  food twin pin). One try/catch around the flag read, both deletes and the flag write: the
  flag is set only after both deletes finished. Decision (plan section 2): remove, do not feed
  the pull from a service-role function: that is a product feature (OI-96), needs a deploy this
  step is not authorised to make, and its readers would have to treat a community row as shared
  data, which no reader is verified for.
regression_test_planned: >
  test/contracts/community_pull_own_rows_behavioral_test.dart (6, real SyncService against the
  paging stub server: no request, no write and no stamp by default even with approved rows
  in the stub; the shared pool holds bundled rows only, asserted on RAW keys because step 3's
  filter hides a pulled food at FoodRepository; an explicit false keeps the removal ON; an
  unreadable configBox keeps it ON; with the switch ON the old pull runs, the pulled food stays
  hidden by the read filter and the exercise leak is back, pinned as the stated rollback-only
  residual; a source pin of the getter's catch direction and opt-out polarity),
  test/contracts/community_pulled_copies_removal_behavioral_test.dart (12: deletes
  account-owned rows only in both boxes with shared and same-name bundled rows surviving, the
  flag surviving a configBox clear; step 3's flag does not suppress it and step 3's delete
  running first gives the same end state; once; a failing exercise delete leaves the flag unset
  while the food rows already went, then retries; an unopened migrationBox; the FAST path of the
  real seedIfNeeded; the SLOW path (a version-bump re-seed); nothing to delete still sets the flag;
  two overlapping calls; a source pin of the awaits and the order; the predicate's shape table; a
  permanent guard that both bundled assets hold no row either predicate would delete),
  test/sync/restore_legacy_paging_behavioral_test.dart (repointed: its setUp sets the switch, so
  the pull's paging tests keep pinning the old body).
  MUTATION PROOF: 25 mutants (17 at build time, 8 more proposed by the B-pass seat B, N18 to N25), each applied once to one source file with the match count checked
  to be exactly 1 (harness `mutate_pull.py` in the session scratchpad), run against the test
  files that can see it, the five lib files checksummed before and verified byte-identical
  after. Result: 17 red, 0 survivors, every failure a real assertion (progress lines show failing
  counts, no compile or load error). Killed by: N1 the early return removed (4 red); N2 flag
  polarity inverted (4); N3 a wrong key (1); N4 the getter catch returning false (1); N5 the
  exercise predicate widened to `source == 'community'` alone (11, including the four
  library_seed upgrade tests, which put such a row with no user_id and expect it to survive);
  N6 the source term dropped (1); N7 the user_id term dropped from the shared food predicate
  (10, incl. step 3's tests); N8 the food leg skipped (4); N9 the exercise leg skipped (7); N10
  the exercise delete keyed on the name (4); N11 the flag set before the deletes (1); N12 the
  flag set despite a throw (1); N13 step 3's flag reused (6); N14 the flag in configBox (5); N15
  the call removed from seedIfNeeded (3); N16 no flag check (1); N17 the food leg deleting by
  `source == 'community'` alone (4); N18 the flag set only when something was deleted (1: the
  nothing-to-delete test); N19 a silent catch (1: the report assertion); N20 / N21 the food /
  exercise delete not awaited (1 each: the source pin; Hive applies deleteAll in memory before its
  first await, so no runtime test can see it); N22 the call not awaited (1: the source pin); N23 the
  food leg on the exercise predicate (3: the legacy `is_custom` food fixture); N24 a release-mode
  catch value in the getter (1: the source pin); N25 a non-String user_id accepted as String only
  (1: the shape table). All 25 red, the five lib files checksummed before and byte-identical after.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_community.dart (one early return), sync_flags.dart, seed_service.dart, exercise_repository.dart; targeted tests green (14 new, the paging file's 40, the four seed upgrade tests, step 3's tests, the engine-tier and public-API contracts)." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "foodBox / exerciseBox no longer receive a pulled row by default; the ones already there are deleted once per device (migrationBox flag); real-Hive tests including a failing delete, an unopened migrationBox and both seedIfNeeded paths." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "No schema change; user_custom_foods and user_custom_exercises columns unchanged." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live 2026-12-03 (read-only SELECT, project dedsavbjuwgarrhphgnl): user_custom_foods 2 rows, 0 approved; user_custom_exercises 19 rows, 0 approved; 0 rows with a NULL user_id." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "Live pg_policies 2026-12-03: one SELECT policy on each table, (SELECT auth.uid()) = user_id, so the pull could only ever read the caller's own approved rows. No policy change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "One fewer request pair at launch (the two paged GETs). Nothing after the call in checkAndSync reads its side effects (the restore-complete broadcast follows it; last_community_sync has no other reader, grepped). The retry controller's sync_community_items op type stays in its not-swept list (the literal remains in the old body)." }
impact_analysis: >
  Stated imperfections. (1) The old-tab residual (cross_account_guard (1)). (2) The switch
  re-opens the exercise leak until OI-570. (3) A tester device that holds a copy from an
  earlier approval loses that SECOND copy at the next launch; the author's own row is in
  customBox and user_custom_exercises and is untouched; the author's own approved custom
  exercise now behaves like an unapproved custom for exerciseBox readers (no copy there).
  (3b) Id-keyed readers (`tool_confirm_card.dart:403`, `tool_dispatcher.dart:2187`,
  `swap_exercise_diff.dart:105`) read `exerciseBox.get(id)` and then fall back to `customBox` by id or by
  scan, so a plan row that held the pulled copy's cloud id still resolves to the owner's own custom
  (checked by the author after the B-pass). (4) The readers' `source == 'community'` branches (swap, pickers, `isLibraryRow`) become
  unreachable after the delete and are kept for a rollback; OI-570 removes them. (5) The
  restore-complete broadcast in checkAndSync now follows the call sooner (it no longer waits
  for two paged GETs). (6) Delivery of other users' approved items does not exist on the client
  (it never did under own-only RLS); OI-96 owns that decision. Device check added to the
  bunched list: a second account on one device never sees the first account's custom
  exercise in the exercise library or the swaps.
---

# The community pull stops copying your own approved food and exercise into shared boxes

## Writer / reader map

See the front matter. One writer (`syncCommunityItems`, two legs) put an account's own row
into two device-wide boxes; 25 sites read `exerciseBox` as one pool; one reader family
(`FoodRepository`) already ignores an account-owned food. The pull is removed rather than
filtered.

## Why remove, not filter or feed

Under own-only access rules the pull can only hand a user their own rows, which they already
hold. A filter that skips a row with a `user_id` makes the whole pull a no-op while keeping the
code; a service-role feed is a product feature (OI-96) and a deploy. Removal is the smallest
change that closes the leak with no live write.

## The delete's predicate, and the mirror it needed

The first plan keyed the exercise delete on `source == 'community'` alone. Review round 1 found
it contradicted step 3 (a community row with no `user_id` is shared data and must survive) and
would have gone red on four existing seed tests that put exactly that row into `exerciseBox`
and run the real `seedIfNeeded`. The shipped predicate is `source == 'community'` AND a
`user_id`; mutant N5 (the widening) reddens eleven tests, N6 (user_id alone) one.
