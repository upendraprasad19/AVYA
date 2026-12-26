---
bug_id: a9dcc7
date: 2026-12-05
batch: media-codex-v32
status: fixed
blast_radius: platform
tier: l_fix
symptom: |
  Library change, not a defect report. Nine more library rows (7 old E rows, 2 N rows) had no animation although the founder had
  approved Codex-made animations for them (104 of 107, 2026-12-05). The three left out (E282 Doorway Isometric Curl, E263 Prone
  Reverse Snow Angel, E283 Table Curl) must not reach users through automatic picks; E282 was on the core list at every level and
  E282 / E283 were same-family fill candidates. Added as seed version 32.
concept: exercise_library_schema
sot_registry_entry: exercise_library_schema
contract_test_path: test/contracts/library_media_codex_v32_contract_test.dart
related_bugs: [b7c3e1, c41a7e]
recurrence: |
  Not a recurrence. Same shape as library v31 (b7c3e1) and v30 (c41a7e): media keys on existing rows, seed bump, upload, and
  re-recorded plan snapshots for a library-data change.
writers:
  - { file: scripts/build_library_media_v16.js, method_or_widget: "media table builder from one Wardroom folder and ledger", line: 1 }
  - { file: scripts/add_library_batch_c_v15.js, method_or_widget: "core-levels stage (S1a record) and media stage", line: 290 }
  - { file: scripts/build_library_injury_additions_v15.js, method_or_widget: "buildRow sibling pool (FROZEN_FAMILIES, LATE_FAMILY_ROWS)", line: 79 }
readers:
  - { file: lib/core/services/seed_service.dart, method_or_widget: "_seedExercises (putAll by id at exercise_library_version 32)", line: 210 }
  - { file: lib/shared/repositories/plan_engine/core_list_selector.dart, method_or_widget: "rankedPool core pool and family fill", line: 271 }
hive_key_prefix: "exerciseBox (exercise_library rows by id); no per-user key"
hive_key_formula: "exerciseBox.put(row['id'], row) in SeedService._seedExercises"
sync_methods:
  - "none: exercise_library is bundle-seeded to Hive; no client sync writes it"
restore_methods:
  - "none: the library is not user data; the next launch re-seeds from the bundle (seed version 32)"
cloud_table: exercise_library
cloud_columns: []
ist_handling:
  - { file: supabase/migrations/CLAUDE.md, method_or_widget: "no date key or counter reset is touched by this change", line: 1 }
provider_invalidations:
  - "none: the seed runs at launch before the providers read the library"
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: shared reference data; no user row is written or read."
forbidden_patterns_checked:
  - { pattern: "a hand edit of assets/data/exercise_library.json that the importer --check does not reproduce", absent: true }
  - { pattern: "a core-list or family path that still reaches E282 / E283 (core_list_pool_gate_test _retired hard zero)", absent: true }
proposed_fix: |
  Ingest the 9 approved pairs; 7 E rows through repicks + entries with released_by (E132 leaves `held`, which ships empty); N22 / N05
  through the media map `_gif`. E282 core_levels [] and, with E283, no variant_family (the retired shape: no automatic pick); E254
  Doorframe Curl core at every level and biceps_curl (founder: takes E282's place). Injury builder freezes the sibling set the table
  was decided against. Seed 31 -> 32. Upload 9 objects.
regression_test_planned: |
  test/contracts/library_media_codex_v32_contract_test.dart, test/contracts/library_seed_v32_upgrade_behavioral_test.dart,
  the v32 pins in test/contracts/library_batch_c_injury_coverage_test.dart, test/plan_generator/core_list_pool_gate_test.dart (retired hard zero).
impact_analysis: |
  Account tier (blast_radius_from_diff on the branch diff). 9 rows show a still and an animation. E282 and E283 take the retired shape
  (still findable by search and swap): the core-list pool and the family fill never reach them by construction; the thin-day top-up's
  second pass (`exercise_selector.dart` `ladder(coreOnly: false)`) has no structural filter, as for every retired row, and is held at 0
  retired picks by the core-list gate's R9 ratchet (`_r9TopUpRetired` empty) over the gate's personas (B-pass F1); the coach's injury
  swap is a user-confirmed preview, not an automatic pick.
  E254 fills their bodyweight Biceps slots. Re-recorded plan snapshots move only bodyweight personas (194 / 192 / 194 / 194 keys).
  Measured cost: E282 was a TIMED hold (unbudgeted, it only spends time); E254 is a rep curl, which does not fit two 30-minute
  bodyweight plans (lose_fat and general_fitness, 4 days, advanced, phase 1 in the goal-training gate's grid): Biceps is at 0 there in
  weeks 1-3. Phones need a new AAB; the web follows the merge. One full-library download grows 370.76 -> 376.07 MB of egress.
touched_layers_checked:
  - { layer: client_code, status: fixed_in_this_batch, evidence: "SeedService._exerciseLibraryVersion 31 -> 32; no other lib/ logic; flutter analyze --no-fatal-infos run before the PR." }
  - { layer: hive_local_state, status: fixed_in_this_batch, evidence: "library_seed_v32_upgrade_behavioral_test.dart: a v31 box ends at v32 with the 12 rows as bundled and every other row unchanged; a v32 box is not rewritten." }
  - { layer: postgres_schema, status: not_applicable, evidence: "media keys, core_levels and variant_family are not cloud columns (backups/live_schema_columns.json); no migration." }
  - { layer: storage_buckets_objects, status: fixed_in_this_batch, evidence: "9 objects, 5,315,824 bytes; the upload and its --verify --only run after CI and the B-pass, on the founder's go." }
---

## Re-recorded plan snapshots (library data only, no plan-engine code change)

| File | Change |
|---|---|
| `test/fixtures/generator_golden_hashes.json` | 194 keys, all bodyweight (recorder `RECORD_GENERATOR_GOLDEN=1`; this host reproduced the fixture on clean main a9d72d8d2) |
| `generator_golden_hashes_{balanced_week,lead_first,loaded_wins}_off.json` | 194 / 192 / 194 keys, all bodyweight (recorded from the current tree with each switch set, the v30 method) |
| `test/fixtures/goal_training_gate_baseline.json` | 217 build / strength hashes and 13 group masks (Build equals OFF by item 1) |
| `goal_training_gate_test.dart` | digests; mains 14547 -> 14554, at bound 3591 -> 3595, accessories 12360 -> 12487, focus mains 29010 -> 29026; `_identicalAccepted` + 5/advanced/bodyweight/30/2; the six Biceps-at-0 plan-weeks above pinned as `_v32BicepsAtZero` |
| `balanced_week_gate_test.dart` | OFF digest |
| `weekly_minimum_gate_test.dart` | ON 657/495 -> 665/487, OFF 587/537/28 -> 588/536/28, OFF zero weeks Biceps 14 -> 9, Core 45 -> 46; arm pairs 21 -> 17, newly trained 34 -> 24 |
| `test/helpers/titration_plateau_gate_lib.dart` | build_muscle and general_fitness under-bottom counts (-5 / +3) and the totals |
| `test/fixtures/day_floor_off_hashes.json` | the bodyweight OFF digests of pairs_p1, pairs_p4 and rep30, taken from the CI run on 923eb8b50 (no recorder short of the 421cd2d2 path) |
| `day_floor_gate_{pairs_p1,pairs_p4,rep30}_test.dart` | bodyweight count tuples behind those digests (thin OFF / gained 14 -> 22, 28 -> 52, 148 -> 160; knock-on 64 -> 72 at rep30; 2C-b swaps 10 -> 12 at p1); every thin day still reaches 3 |
| `repeat_minutes_gate_test.dart` | three bodyweight reach tuples (30->45, 30->60, 45->60) from the same CI run |

## Found by CI: Ruling 5c lost its only real trigger

CI on 923eb8b50 reddened `oi489_timed_hold_real_engine_test.dart` (Upper Pull 34.5 -> 32.7 minutes in the two Ruling 5c cases). The first
response, re-pinning the minutes, was wrong: with E282 (a timed hold, unbudgeted) out of every automatic pick, the Upper Pull day no longer goes over
its clock, so the guard in `session_set_allocator.dart` (Ruling 5c, the `evictFor` call under pass A's forced lead) never fires. Measured: the guard
removed changes 0 of 1,152 plans (4 goals x 4 tiers x 4 day counts x 3 levels x 30 / 45 minutes x phases 1-3, finisher reserve off, no injuries), and
the re-pinned test stayed green with it removed: a vacuous pin. Fix: the two 5c cases now run on the v31 rows of E282 / E283 / E254
(`beforeV32`, put into the test's own box and restored in a tear-down), the world that found the rule; the minutes stay at 34.5. A hold-heavy day can
still come back through a custom or future library row, so the rule stays and stays guarded.

## Mutations (rule 21)

Each confirmed applied (`grep -c`) and restored (importer `--check` byte-identical afterwards).

| Mutation | Tests red |
|---|---|
| `_exerciseLibraryVersion` left at 31 | 1 (v32 upgrade test) |
| E283 given `variant_family: biceps_curl` again (importer format) | 3 (v32 contract retired shape, core-fields "no family" set, v32 bundle digest) |
| `FROZEN_FAMILIES` without E282 | 2 (the v32 source pin, the from-scratch injury table build) |
| `LATE_FAMILY_ROWS` emptied | 2 (the v32 source pin, the from-scratch injury table build) |
| Ruling 5c `evictFor` block removed from `session_set_allocator.dart` (`grep -c 'bringsMajor: pick.groups'` = 0), with the v31 rows in the 5c cases | 2 (both 5c cases); with the v32 rows instead: 0, the vacuous pin above |
