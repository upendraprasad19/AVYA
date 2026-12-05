# Plan: 9 more Codex animations (6 E rows, 1 held E row, 2 N rows) and E282 off the core list, library v32 — r1

Branch `media-codex-v32`, base origin/main a9d72d8d2. Blast radius: account (library data, the media table, a Storage upload, the seed constant).
Execution mode (§4.12.7): inline, one worktree, one writer. Reviewers and the B-pass are fresh Sonnet subagents.

**Founder approval, 2026-12-05 chat.** "So we got approved a few more exercises. Total now is 104 out of 107 ... Three I uh, three exercises I left them.
Maybe we can remove them from uh, core list", then "Yes, start v32" to the question "add the 9 and take Doorway Isometric Curl off the core list".
"Start v32" is NOT a go for live steps: the Storage upload and the merge each get their own explicit go.

Recipe: exactly the v31 batch, `docs/plans/2026-12-02-media-codex-95.md` (r3, converged; its r2/r3 amendments are the rules here), PR #401 `f9a57379`.
Only the differences and the new facts are written below. OI-443.

## What exists (checked 2026-12-05 against the files)
- The founder's untracked hand-over folder `assets/exercise animations/missing-109/handoff-95/` now holds 104 pairs (`manifest.json` count 104).
  The 95 of v31 are unchanged (same sha256). 9 are new, each the exact file the founder marked Okay in
  `output/codex-production/review-feedback.json` (the gallery's sha256 equals the manifest's; re-hashed 2026-12-05: 0 mismatches,
  all 720x720, endless (`loop` 0), under 1,500,000 bytes, thumbnails 192x192):

  | gif | row | name | bytes | frames | how it is wired |
  |---|---|---|---|---|---|
  | 9105 | E132 | Pallof Press | 319,340 | 10 | old row, **held** today (`held: [{E132, 0979}]`): moves to `entries`, `repicks` replaces 0979 |
  | 9109 | N22 | Weighted Russian Twist | 339,906 | 8 | media map `_gif` |
  | 9110 | E090 | Suitcase Carry | 835,126 | 36 | old row, no pick |
  | 9137 | E246 | Machine Low Row | 408,334 | 10 | old row, no pick |
  | 9152 | E270 | Self-Resisted Triceps Extension | 671,324 | 10 | old row, no pick |
  | 9169 | E080 | Hip Flexor Stretch | 470,550 | 20 | old row, no pick |
  | 9174 | E181 | Zercher Carry | 809,950 | 36 | old row, no pick |
  | 9202 | N05 | 90/90 Hip Switch | 249,398 | 15 | media map `_gif` |
  | 9205 | E208 | Hip Circles | 1,211,896 | 128 | old row, no pick; **removal-slated shape** (`core_levels` [], no `variant_family`): legal under rule P4 because its entry carries `released_by` (v31 R1/T4) |

  Total 5,315,824 B. Every Codex record that carries the approved sha256 also carries one `sourceSHA256` (9 of 9; scratchpad
  `v32/records.json`), so no sheet-hash or animation-self fallback is needed.
- The three left out (founder): E282 Doorway Isometric Curl (verdict "incorrect"), E263 Prone Reverse Snow Angel and E283 Table Curl
  ("remove"). E263 and E283 already have `core_levels: []`. **E282 has `core_levels: [beginner, intermediate, advanced]`**
  (Library Batch S1a Table A, `scripts/data/library_s1_core_levels.json` record `before [beginner]`, `after [b, i, a]`).
- `core_levels` is NOT a cloud column (S1a plan line 10, `backups/live_schema_columns.json`): no migration for either change.

## Changes
A. **Ingest** (founder's Wardroom folder, untracked, primary checkout): copy the 9 pairs into `webp-720/` and `thumbnails-192/`, append 9 ledger entries
   in the v31 shape (`provenance.note` "Codex key-pose sheets, no source GIF", `sourceSHA256` from the record). Same script as v31 (`ingest_real.js`), limited
   to the 9 stems, refusing if any stem or file already exists; ledger copy kept outside the repo first; every copied file re-hashed.
B. **Picks record**: 7 new `repicks` (E132 `replaces: "0979"`, the other six `replaces: null`), `decided_by` = this chat date + review gallery. `picks` untouched.
C. **Input file**: 7 `entries` with `equipment_checked: true` and `released_by`; E132 leaves `held` (which becomes `[]`; the builder and P-rules must accept an
   empty list, as `retag_waits` already is). The equipment-check record (`held.rows` with E132, `equipment_mismatch`) is NOT edited (P3, rollback). E132's basis:
   the Codex brief's equipment is `cables` = the row's `equipment_needed`, and the founder approved the cable picture (the founder's review notes asked for the cable and plates to show).
D. **Media map**: N22 and N05 gain `_gif` only. `scripts/library_batch_c_scope.js`: their `library_batch_c_source.json` records move off `action: "none"` if they carry it
   (C4), and `_meta.inputs_sha256` is re-pinned from `--check`; `--check` must end "OK (C1 to C6)".
E. **E282 off the core list.** The S1a record entry for E282 changes `after` to `[]` (its `before` stays `[beginner]`, the pre-S1a value) and the library row is set to
   `[]` by the importer run (the row must be put at a value the stage accepts: the stage maps `before`->`after` and treats `after` as a no-op; the row today is
   `[b,i,a]`, which is neither once `after` is `[]`, so the record's note gains a line and the row is set by a one-off node edit of the library before the
   importer run, never typed by hand). `library_s1_core_levels_test.dart` Table A: `'E282': []` with a comment (founder 2026-12-05: the animation was rejected).
   The pool question (does any user lose their last biceps row?): the bodyweight/household Biceps core pool keeps E268 Self-Resisted Bicep Curl and E269 Towel
   Bicep Curl at every level; Task 0 re-checks by listing every core-list Biceps row per equipment tier and level before and after, and the plan-generator sweeps run on
   CI (the library is one of their inputs).
F. **Build steps** (as v31 T1): builder `--old-rows ... --write` then `--check`; importer and `--check`; stills `--src <folder>` and `--check` (9 new stills); seed
   `_exerciseLibraryVersion` 31 -> 32 with a v32 comment block; every current-version literal in the library upgrade tests (repo-wide grep for the literal and for
   "(v31)" in titles/comments, never a typed list).
G. **Tests**:
   - helper `test/helpers/library_media_codex_v32.dart` (`mediaCodexRowIdsV32`, `withoutMediaV32`), composed into every upgrade digest after `withoutMediaV31`
     (only inside digest expressions); new `library_seed_v32_upgrade_behavioral_test.dart` (v31 box -> v32 writes exactly the 9 rows' media keys and E282's
     `core_levels`; a box already at 32 is not rewritten; mutation: constant left at 31 -> red).
   - `library_media_codex_95_contract_test.dart`: `_waiting` shrinks to the 3 left-out rows (E282, E263, E283), which must still have no `media_slug`.
     A new `library_media_codex_v32_contract_test.dart` pins the 9 stems/ids/gifs as data (not read from the manifest), each row's slug, and E282's empty core list.
   - P8 repick pin grows from 79 to 86 pairs.
   - **Repoints** (each run red-then-green, the inverse case kept):
     `library_media_table_test.dart:684,701,708` (P7 `take('held','E132')`: held is empty now; P7 is re-expressed as the E230 pattern on E132, which is in `entries`
     with `released_by` and still listed in the equipment-check `held.rows`: removing `released_by` must be a P7 violation, blank must be one, present is clean);
     `:523` (P3 removes E132 from `held.rows`: keeps working, re-check); `:168` leg (e) "an N05 row added (its map entry has no gif)" -> a synthetic N row whose
     map entry has no `_gif` (no real unmapped N row remains); `library_media_importer_test.dart:1042` (N22 as "unmapped row carries no media keys") -> the same
     synthetic case or a temp source without N22's `_gif`; `library_v30_two_new_two_retag_contract_test.dart:147` (E132 has no `media_slug`) -> E132 shows
     `9105-pallof-press` and `0979-...` is shown only by G0979; the sheet overflow worst-case set in `exercise_plate_sheet_test.dart` (E132, E246, E263) shrinks to E263
     (stays green; note it).
   - Grep `test/` for every changed row id and for the words "still in review", "twelve", "12 rows" before editing; same for counts 859/860/642/218/370,757,110.
H. **Docs and pins**: EXERCISE_MEDIA (section 1 counts -> 868 files, 869 rows, 376,072,934 B, seed 32, repicks 86, held 0, entries 225), GO_LIVE_CHECKLIST 5.5 and 5.8,
   `docs/reference/exercise-library.md`, `docs/naming_conventions.md` (gif range note, held count), `plate_flags.dart` comment figures, `docs/sot_registry.yaml` line ranges
   that move with the seed comment (inserted-lines rule, all cites of `seed_service.dart`), OI-443 text, the codex-95 docs that name "12 still at Codex",
   closure ledger `docs/audit/media-codex-v32.closure.yaml`, diagnose doc, plan-review record, B-pass review file, context-artifact budget if a doc drifts.

## No cloud migration
As v31: the cloud tuples exclude the media keys, and `core_levels` is not a cloud column. Nothing touches Edge Functions, Postgres, app Dart logic besides the seed
constant, or `plan_generator.dart`.

## Not in scope
E263 and E283 (already off the core list; they stay in the library without an animation), deleting E282 (founder said core list only), an AAB/APK build, Codex's working folders.

## Rollback
Whole batch: revert every file; seed to **33**, never back; delete the 9 objects with `upload_exercise_media.js --delete-object ... --execute --confirm-bucket exercise-media`.
E282's core list comes back with the revert (the record's `after` returns to `[b,i,a]`).

## Live steps, in order, each on its own founder go
1. Storage total pre-check (900 MB rule: ~371.2 MB + 5.3 MB), `upload_exercise_media.js --only <9 slugs> --execute --report <outside repo>`, `--verify --only <9 slugs>`.
2. The merge (`safe_pr_merge.sh`), after CI green and the B-pass accepted. The web app follows the merge; phones need a new AAB (not in scope).

## Verification
Builder/importer/stills/scope `--check`; the media-table, old-rows, importer, stills, seed upgrade, S1 core-levels, core-list pool, plate/sheet tests; `flutter analyze
--no-fatal-infos` (whole project); the pre-commit gate loop; PR CI (full suite + sweeps); upload `--verify`.

## r2 amendments (review 1: NOT converged, two seats; founder decision 2026-12-05 "Block both"; each overrides the r1 text where they differ)

**K1 (seat B P0, founder decision) core list alone does not stop E282 being picked.** `core_list_selector.dart:271-301`: an empty core pool falls to a
same-`variant_family` fill (row core only at a higher level or nowhere, `suitable_for` at the level). Measured by seat B on the real `generateV4`
(4 tiers x 3 levels x 3/4/5/6 days x phases 1/3/5 x 2 goals): E282 core picks 14/15/15 today; with `core_levels: []` alone it returns as a FILL pick 5/6/6
(bodyweight Pull B has three Biceps slots, the core list two). E283 Table Curl (no animation, founder "remove") is a fill candidate today.
Founder, asked in chat with both options: "Block both". Mechanism: E282 AND E283 lose `variant_family` (the key is deleted; E263's shape) and E282's
`core_levels` becomes `[]`. Core `[]` + no family is the library's "retired" shape: the fill path cannot reach it (no family), and the core-list gate's
`_retired` hard zero (`core_list_pool_gate_test.dart:53-54,340`) forbids any pick of such a row over its 1,036 personas, so the gate now guards both rows
(top-up included). Both stay `is_active` in the library: search, hand-pick and swap still find them. `variant_family` is not a cloud column (0 hits in
`backups/live_schema_columns.json`; `seed_exercise_library.js:507` lists it JSON-only).
Mechanism checked on a trial tree: a node edit of the library with the importer's own `format()`, plus the S1a record's E282 `after: []`, gives importer
`--check` "byte-identical to a fresh import" (the importer carries kept rows' keys from the base library, so the deletion survives).

**K2 the importer record (seat B F4).** E282's record entry keeps `before: [beginner]` (its pre-S1a fixture value) and takes `after: []`; the record `_note`
gains one sentence (v32, founder 2026-12-05). "Never typed" means a node script, then `--check`.

**K3 injury-table builder self-inclusion (found on the trial tree).** `scripts/build_library_injury_additions_v15.js:73` reads same-family ORIGINAL siblings
from the live library; with E282/E283 out of `biceps_curl` the from-scratch build's reason text for 26 G rows changes (the "all N same-family
originals" count drops by 2, tokens identical; 24+ rows listed), so `library_batch_c_injury_coverage_test.dart:583` goes red. Fix in the builder, the S1b-3 precedent (`FROZEN_ORIGINALS`):
a constant `FROZEN_FAMILIES = { E282: 'biceps_curl', E283: 'biceps_curl' }` used only while the library row has NO `variant_family` (so a row is never
counted under two families and the freeze cannot shadow a later real family). Tests: the builder source carries the two entries; each frozen family equals
the committed v13 table's `variant_family` (`scripts/data/library_core_fields_v13.json`, the base fixture has no family field); each frozen row is in the
library with no `variant_family` (else the freeze is dead); mutation: drop one entry -> the from-scratch test is red. The committed injury table is NOT edited.

**K4 pins seat A/B found (each run red then green).** `exercise_library_core_fields_contract_test.dart:151-158` counts 136/166/138 -> 135/165/137 (title names
v32); the same file's "variant_family is absent exactly on the discarded rows that are still in the library" set gains E282 and E283 (named as v32's
founder exception, not as discarded rows); `library_s1_core_levels_test.dart:39` Table A `'E282': []` (with the founder line; the record test's
"after = Table A" follows); `library_media_codex_95_contract_test.dart:163-166` ("no other 91xx/92xx row") subtracts the v32 ids; `library_media_table_test.dart:523`
P3: move E132 from `entries` back into `held` in the test first, positive control clean, then the record removal fires (seat A F1); `:108-112` 641 -> 643 files,
642 -> 644 rows; `core_list_pool_behavioral_test.dart:397-414` named and run.

**K5 digest helper (seat A F4).** The v32 helper is `beforeV32(lib)`: strips the 9 rows' media keys AND restores E282 `core_levels [b,i,a]` + `variant_family`
biceps_curl and E283 `variant_family` biceps_curl at the key position they had (the importer's order: `variant_family` after `high_impact`, before the media
keys), composed into every digest expression after `withoutMediaV31`. The v32 upgrade test pins that a v31 box -> v32 rewrites exactly those 11 rows.

**K6 generator goldens and gates (seat A F5, seat B F2).** The library is an input of `generator_golden_test.dart` (1,010 keys) and the kill-switch golden files
(`*_kill_switch_golden_test.dart`: balanced_week, lead_first, loaded_wins, day_floor) and `goal_training_gate_test`'s baseline. Task: run them on the tree; re-record
ONLY the keys that change, with the recorder each test's header names; the diagnose doc names the changed key count per file and states the cause (E282/E283
leave the bodyweight Biceps pools). First prove the Windows recording is faithful: run the golden test on clean `main` here; if it is not green, recording happens
in CI's environment (a workflow artifact) instead, never from a host that is red on main. `core_list_pool_gate_test` and the 2,304-plan audit are run before/after;
expected: no Biceps slot dropped (seat B measured 0 drops with core-only; re-measure with the family removed).

**K7 wording (seat A F6, F7).** P7's id set comes from `equipment_mismatch.rows` / `movement_mismatch.rows` (helper `:182-184`), not `held.rows`; removing E132's
`released_by` also fires P8, and the test expects both. Scope script: N05/N22 have no `picture_checked`/`identity_checked` record, so only C6's `inputs_sha256`
re-pin changes.

**K8 docs (seat A F8)** add: `docs/reference/exercise-library.md:17` (644, 0 rows without, 225 old E rows), EXERCISE_MEDIA lines 31/73/146, `docs/naming_conventions.md:267`,
`docs/audit/media-codex-95.closure.yaml` W1-WAITING -> `closed_in_commit` (9 released; E282/E283/E263 left out by the founder, E282/E283 blocked from auto-picks),
importer test comment `:1039-1040`, `lib/shared/repositories/plan_engine/CLAUDE.md` "Core-list depth" needs no edit (generic). Blast radius stays account
(library data; no `lib/` logic, `plan_generator.dart` and the selector untouched).

## r3 amendments (review 2: NOT converged; founder decision 2026-12-05 "Should Doorframe Curl take its place : ok"; each overrides earlier text)

**K9 (review 2 F1, P1) a bodyweight curl slot would drop.** Pull + Core slotsB has three Biceps elbow_flexion slots (`split_resolver.dart:651-661`); with E282
and E283 out, the bodyweight core Biceps pool is E268 and E269 only and the fill has no family sibling left (E254, E281 have no family), so the third
slot is a `drop` (114 golden keys moved, all grid:bodyweight). Founder, shown the cost: **E254 Doorframe Curl takes E282's core-list place**: `core_levels`
[beginner, intermediate, advanced] and `variant_family: biceps_curl` (same `doorway` equipment, same `[elbow]` tag, same `elbow_flexion` / Biceps focus,
animation 9184 since v31). Mechanism: a new S1a record entry `{E254, before: [], after: [b, i, a]}` (it is a kept row) and `variant_family` inserted
after `high_impact`, before the media keys (importer key order), by the node edit, then importer `--check`. Effects: per-level core counts stay
136/166/138 (E282 -1, E254 +1, the pin's title names both); the "no family exactly on the discarded rows" set gains E282, E283 and loses E254; the
v31 P4 pin "the shaped entries are exactly these eight" loses E254 and gains E208 (its shape is removal-slated, v32 entry with `released_by`);
Table A gains `'E254': [_b, _i, _a]`.

**K10 injury builder, final form.** Two constants in `build_library_injury_additions_v15.js`, both keeping the founder-approved table reproducible:
`FROZEN_FAMILIES = {E282: 'biceps_curl', E283: 'biceps_curl'}` (an original whose family v32 removed still counts as an original of the family it had,
used only while the library row has no `variant_family`), and `LATE_FAMILY_ROWS = ['E254']` (a row that joined a family after the table was decided is
not a sibling for the table's floor/majority, so a from-scratch build reproduces the committed reasons). Tests: source pins of both; frozen family =
the v13 table's `variant_family`; each frozen row has no family in the library; E254's library family is `biceps_curl`; the biceps_curl floor and
majority tokens are the same with and without the two constants (review 2 F5); mutation of each constant reddens the from-scratch test.

**K11 (review 2 F2) re-records.** Method (v30 precedent `d788831be`, diagnose c41a7e): run every plan-generator gate and engine behavioural test that read
the shipped library (list from `git show --stat d788831be` plus `generator_golden_test`, `day_floor_kill_switch_test` `RECORD_DAY_FLOOR_HASHES`, the three
switch-off goldens and `goal_training_gate_test`); a golden with a recorder is re-recorded with it; a pinned count or digest with no recorder takes the
value the test prints, each change listed in the diagnose doc with its file and cause (E254 for E282 in bodyweight Biceps pools). This host reproduces
`generator_golden_test` on clean main (run 2026-12-05 at a9d72d8d2: 7/7 green, 72 s), so its recording is trusted here; anything else that is red on
clean main on this host is taken from CI's printed values instead.

**K12 (review 2 F3, F4) wording.** The guards for E282/E283 are the core-list gate's `_retired` hard zero AND R9 ratchet (`core_list_pool_gate_test.dart:53,77`)
and the injury sweeps' `expect(t.flagged, 0)` (`injury_floor_sweep_lib.dart:130,307`). Repeat pins can re-pin a saved E282 by name (`buildPinnedDays`):
only testing accounts exist (CLAUDE.md §1), stated. Rollback also restores `variant_family` on E282/E283, removes E254's, drops the two builder constants
and the S1a record entries (E282 back to `after [b,i,a]`, E254's entry removed). "Not in scope" now reads: E263 untouched (already off the core list and
with no family); E282 and E283 stay in the library. r1 G's "exactly E282's core_levels" is superseded: the v32 upgrade rewrites 12 rows (the 9 media rows,
E282, E283, E254). `core_list_pool_behavioral_test.dart` lives in `test/contracts/` and is run, not claimed as a pin.

## Found by CI on 923eb8b50 (after r3; recorded before the round-3 review)

**K13.** Ruling 5c (`session_set_allocator.dart`, the `evictFor` under pass A's forced lead) had E282's timed hold as its only real-library trigger:
with v32 the guard removed changes 0 of 1,152 plans. The 5c cases in `oi489_timed_hold_real_engine_test.dart` now run on the v31 rows of E282 / E283 /
E254 (`beforeV32`, in the test's own box, restored after), so the guard is mutation-proven again (2 red). Also from that CI run: the bodyweight OFF
digests of three day-floor blocks (`day_floor_off_hashes.json`) and three bodyweight reach tuples of `repeat_minutes_gate_test.dart` (diagnose a9dcc7).

**K14 (review 3 P1, founder decision 2026-12-05).** The Biceps-at-0 cost (lose_fat and general_fitness, 4 days, advanced, bodyweight, 30 minutes,
phase 1, weeks 1-3) is accepted: "Yeah, we will accept it. That's okay. Any advanced lifter will not select only bodyweight exercise for his training. So that is fine."
