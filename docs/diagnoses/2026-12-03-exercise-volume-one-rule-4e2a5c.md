---
bug_id: 4e2a5c
date: 2026-12-03
batch: coach-parity-l4e-ii-a1
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. Training volume had four
  rules. The app stores and shows the sum of weight x reps over a log's sets (a pyramid 100x5 + 60x10 = 1100).
  The coach's getProgressSummary summed each cloud summary row's max weight x cumulative reps (1500 for that
  pyramid), over liveSummaryRows, which keeps twin rows of one exercise on one day that the app holds as one log.
  getExerciseHistory gave round(max weight x total reps) per session. On the device, the Profile Service Record's
  lifetime total summed stored volume_kg only, so a restored log with no set rows (which stores no volume_kg) counted
  0 there and weight x reps on the Rank Ladder: two different lifetime totals in one app.
concept: >
  A second derivation of what the app already decides (the initiative's class). One rule, written once per language:
  lib/core/utils/exercise_volume.dart (volumeOfSetMaps, exlogRowVolume) and _shared/set_rows.ts (volumeOfSets,
  volumeOfLog), held equal by one fixture both sides run. Every writer fold of volume_kg, both lifetime totals, the
  receipt's with-sets sum and both coach tools go through it, over the logs the app holds after its restore.
sot_registry_entry: >
  exercise_volume_rule (new concept): writers logExercise / editLog / the day-move merge / the restore / the key
  migrator; readers the receipt, both lifetime totals, set_rows.ts, getProgressSummary, getExerciseHistory;
  behavioral_test_path test/contracts/exercise_volume_rule_parity_test.dart. wle_live_summary_read_contract's volume
  sentence and getProgressSummary fields_read refreshed; the two lifetime readers' fields_read gain sets.
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise — volume_kg = volumeOfSetMaps(cleanedSets)", line: 265 }
  - { file: lib/core/services/workout_write_service.dart, method: "moveExerciseLogs sideVolume — the set branch", line: 1205 }
  - { file: lib/core/services/workout_write_service.dart, method: "editLog — volume_kg from the new sets", line: 1488 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs — volume_kg inside the non-empty set join", line: 1271 }
  - { file: lib/core/services/exlog_key_migrator.dart, method: "migrate — merged twin rows", line: 130 }
readers:
  - { file: lib/features/train/widgets/workout_receipt_card.dart, method: "fromExerciseLogs — each row by exlogRowVolume (B-pass)", line: 477 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "totalLifetimeVolumeKg — Rank Ladder", line: 923 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "getAllExerciseLogKeysForLifetimeSum — Profile Service Record", line: 1794 }
  - { file: supabase/functions/_shared/set_rows.ts, method: "volumeOfSets / volumeOfLog — the server port", line: 62 }
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method: "readDaySets / windowVolume — the window's volume", line: 89 }
  - { file: supabase/functions/_shared/tools/progress/getExerciseHistory.ts, method: "volumeFields — each session's volume", line: 73 }
hive_key_prefix: exlog_ (value semantics only; no key change).
hive_key_formula: unchanged.
sync_methods: none changed (the push sends the same rows).
restore_methods: _restoreExerciseLogs (its volume fold now calls volumeOfSetMaps; byte-identical values).
cloud_table: none changed; the coach tool reads workout_log_sets as well as workout_log_exercises.
cloud_columns: none changed.
contract_test_path: test/contracts/exercise_volume_rule_parity_test.dart
related_bugs: [4e1a7c, 7b3e9d, 4c7e1a, b2b6c1]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30),
  not a recurrence of a fixed bug. Nearest prior: 4e1a7c (the PR value ported over the same restore port,
  restoredExerciseLogs, which this piece reuses). The Service Record / Rank Ladder split is the writer/reader drift
  class inside the app: two readers of one stored field with different fallbacks. Known-good fix: one rule, one
  fixture both sides run, every reader through it.
ist_handling: >
  The window is istDatesEnding(periodDays); the set read selects the v5 ids of those IST dates; a log's day is the
  restore's (the v5 id map, else the IST date of completed_at, else today). No new date key.
cross_account_guard: >
  Both set reads are .eq("user_id", ctx.userId) and bounded by that user's window day ids (or the bucket id plus the
  user's own in-window exercise ids). No write. The device readers walk the user-scoped workout box only.
provider_invalidations: none (no new writer; the stored values are unchanged).
telemetry_op_types: >
  None new. getProgressSummary logs a failed or cut set read by its label only (getProgressSummary:sets#i,
  getProgressSummary:bucketSets#i), never the error message.
forbidden_patterns_checked: >
  A volume of 0 when the sets could not be read (null + volume_unavailable instead); a fallback to the summary row's
  weight x reps on a log that has sets; the missing-date bucket in the first set read; a reader that sums stored
  volume_kg alone. No user id or score in the repo (public).
proposed_fix: >
  (1) exercise_volume.dart, and the five Dart folds onto volumeOfSetMaps. (2) Both lifetime readers onto
  exlogRowVolume; the receipt's with-sets sum onto volumeOfSetMaps. (3) set_rows.ts volumeOfSets / volumeOfLog.
  (4) getProgressSummary: the restore port over the window's rows, the window days' set rows read in the same
  Promise.all, a bucket second step, volume_estimated / volume_unavailable. (5) getExerciseHistory: per-session
  volumeOfLog, null when the values could not be read, best_volume_kg over non-null entries. (6) Two parity text
  pairs (getProgressSummary.completeDays widened, getExerciseHistory.values parenthetical).
regression_test_planned: >
  test/contracts/exercise_volume_rule_parity_test.dart (fixture + exlogRowVolume + the two lifetime readers);
  supabase/functions/_shared/set_rows_volume_test.ts; getProgressSummary_test.ts (11 new cases); getExerciseHistory_test.ts
  (2 new, 2 changed); get_progress_summary_math_test.dart (repointed); parity_text_rules_test.ts (ON golden
  re-captured, OFF golden unchanged); server_text_snapshot_paths_test.dart (three words declared);
  blast_radius_sync_engine_platform_test.dart (exercise_volume.dart is platform).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "Five writer folds and three readers moved onto exercise_volume.dart; flutter analyze clean; the 100 test files naming the changed symbols green after the two fixes listed below." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "exercise_volume_rule_parity_test.dart writes four exlog_ shapes and one wlog_ row into a real box; both lifetime readers return 3000." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "workout_log_sets columns read (SET_COLUMNS) are those pr_value.ts already reads; in backups/live_schema_columns.json; no schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change; the stored volume_kg values are byte-identical (same casts, same fold)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy deploys after the merge; recorded in the Live section." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron reads either tool." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "The tools read with the service client scoped by user_id; no policy touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the two changed descriptions (parity pairs, ON golden re-captured)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "One fixture (volume_fixture.json) in the raw cloud-set shape is run by the Dart rule and by appSetOf + volumeOfSets." }
impact_analysis: >
  Platform tier (ai-proxy tools + the sync engine's restore fold). The coach states volume as the app does; a pyramid
  no longer reads 36 % high; twin rows of one exercise on one day count once. On the device the Profile Service
  Record's lifetime total rises to the Rank Ladder's for restored no-set logs; every stored volume_kg is unchanged.
  OFF (DISABLE_COACH_PARITY_TEXT_RULES) restores the descriptions, not the output shapes. Rollback: redeploy the
  previous ai-proxy payload; the device half reverts with the next build.
---

# Training volume has one rule (OI-538 Landing 4e-ii-a1)

## What was wrong
See the symptom. In one line: four places computed volume four ways, and two of them disagreed inside the app.

## The fix
- `lib/core/utils/exercise_volume.dart`: `volumeOfSetMaps` (the sum of `weight_kg x reps`; a non-Map entry skipped,
  a non-number weight 0, reps truncated) and `exlogRowVolume` (sets, else a stored `volume_kg` > 0, else
  `weight_kg x reps_completed` when both > 0, else 0).
- The five writer folds call `volumeOfSetMaps`: `logExercise`, `editLog`, the day-move merge's set branch, the
  restore and the key migrator. Same casts, same left-to-right fold from 0.0, so every stored value is byte-identical.
- The receipt's with-sets sum calls `volumeOfSetMaps`; its no-set branch keeps the stored value.
- Both lifetime readers call `exlogRowVolume`. The Service Record total now equals the Rank Ladder's.
- `_shared/set_rows.ts`: `volumeOfSets` and `volumeOfLog` (sets non-empty: their sum, exact; else weight x total
  reps, `estimated`). The casts are inline, so `set_rows.ts` imports nothing (no cycle through `pr_value.ts`).
- `getProgressSummary`: volume is the restore port (`restoredExerciseLogs`, one log per day and exercise name) over
  the window's summary rows with the window days' set rows joined, each log through `volumeOfLog`. The set read uses
  the window's v5 day ids WITHOUT the missing-date bucket (chunks of 100, 4 in flight through `inPool`, now exported
  from `pr_value.ts`, 10 pages each), in the same `Promise.all` as the other reads. The bucket's set rows are read in
  a second step only when a live in-window summary carries the bucket id, keyed by those rows' exercise ids. A failed
  or cut set read gives `total_volume_kg: null` and `volume_unavailable: true`; every other number stands and
  `truncated` keeps meaning the other reads. A counted log with no set rows sets `volume_estimated: true`.
  `workouts_completed` and `pr_count` still come from `liveSummaryRows` (adherence is 4e-ii-b).
- `getExerciseHistory`: each session's `total_volume_kg` is `volumeOfLog` rounded, with `volume_estimated` on a
  session with no set rows; null for every session when the values could not be read (`pr_values_unavailable`, its
  note now says volume too); `best_volume_kg` is the max over non-null entries, else null.
- Texts: `getProgressSummary.completeDays` widened to the span from "total volume lifted (...)" to "days nutrition was
  logged" (legacy widened to the pre-3d-iii bytes, so the OFF golden is unchanged); `getExerciseHistory.values`'s
  parenthetical. The ON golden is re-captured. `volume_estimated`, `volume_unavailable` (tool fields) and
  `workout_log_sets` (db) are declared words.
- 365 days of daily training (25 sets a day, 9,125 set rows) is read inside the budget: the Deno test asserts at most
  40 set calls, and the run logged 11.

## Stated
- Both tools use the restore port. They agree except where one (day, name) holds rows under different `exercise_id`
  spellings: `getExerciseHistory` reads `ilike exercise_id` only, `getProgressSummary` reads every row of the day and
  keeps the restore's winner. This is the OI-567 residual (founder question (a)), pinned by the twin test.
- The restore collapses missing-date-bucket summaries ACROSS days (one per `bucket|exercise_id`) and joins that
  exercise's bucket sets from every day, as on the device: volume counts that one winner, while `workouts_completed`
  counts each day. The two-day bucket test pins it.
- A bucket row with an unparseable `completed_at` is volume TODAY (the restore's fallback), valued from its set rows
  (B-pass A-F1), but no workout day (`resolveDay` null). A summary with a non-v5 or null `workout_log_id` is never read. The window reads carry no
  `completed_at >= 2020` bound (the ids bound them).
- A non-number weight in a set map is 0 on the device (it was a cast throw); every writer stores a double, so no
  stored row changes.
- The Dart lifetime fallback multiplies `reps_completed` as a double, TS truncates it: equal for the integer reps the
  column holds.
- `getAllExerciseLogKeysForLifetimeSum` now returns a 0.0 entry for a row with no volume (its one caller sums).
- `DISABLE_COACH_PARITY_TEXT_RULES=true` restores the descriptions, not the output shapes: with it the history
  description says "best weight × total reps" while the value is the set sum.

- A day-move merge where one side has sets and the other none stores the sum of both sides' volumes, while every
  reader values the merged row by its sets (the set side only): the merged row keeps only the set side's sets. This is
  the shape before 4e-ii-a1 too; the readers agree with each other.

## Gate-loop fixes before review
- `blast_radius_sync_engine_platform_test.dart` found `exercise_volume.dart` reached by the sync engine below
  platform: it gains an exact-path platform rule in `docs/blast_radius.yaml` and a line in the test's `_engine`.
- `server_text_snapshot_paths_test.dart` found two snake_case words in strings: the bucket read's label became
  `getProgressSummary:bucketSets`, and `workout_log_sets` is declared a `db` word.

## Mutations
17 mutants (`a1_mutate.py`: each confirmed applied by an exact single-occurrence replace, the file restored from a
copy and its sha256 checked). Every one is red by an assertion (a Deno or flutter summary line with failures, no load
error):
- **getProgressSummary:** the fold as the row's weight x reps (5 red); the set join skipped (6); each summary restored
  alone, so twins count twice (3); the bucket step dropped (3); the set-read catch rethrowing (2); a failed first-step
  read giving 0 (2); a failed bucket read giving 0 (1); a cut read ignored (1); the bucket id in the first step (2);
  the window filter dropped (1); `volume_estimated` never set (3).
- **getExerciseHistory:** `best_volume_kg` over nulls (2); the volume given when the values could not be read (2).
- **set_rows.ts:** an empty `sets` list treated as having sets (1).
- **Dart:** `volumeOfSetMaps` reps as a double (1); the Service Record back to stored `volume_kg` only (1); the Rank
  Ladder back to stored `volume_kg` only (1).

## B-pass fold (3 seats, no P0/P1; ledger `docs/audit/coach-parity-l4e2a1-bpass.closure.yaml`)
- A-F1: the bucket set read is keyed by every bucket summary row, not only the live ones (a bucket row with an
  unreadable `completed_at` is placed on today by the restore while `resolveDay` leaves it out of the live rows).
- A-F2: a throw inside the pure volume fold (and in the day-id computation) is volume unavailable, never the tool.
- A-F3: the bucket step is one more serial read. Measured live (read-only SQL, 2026-12-03): 0 bucket summary rows,
  0 bucket set rows, at most 823 set rows for one user. No change.
- A-F4: a no-set log whose weight or reps is not > 0 is an exact 0, not `volume_estimated` (the app counts it 0 too).
  `getExerciseHistory`'s per-session flag follows; its best is one of those flagged sessions.
- B-F1: the receipt values each row by `exlogRowVolume` (a zeroed no-set row with weight and reps was 0 on the receipt
  and 400 on Home / Profile); the session receipt sums `volumeOfSetMaps` per saved set.
- B-F2: the day-move merge values a no-set side by `exlogRowVolume` (a restored row stores no `volume_kg`, so the
  merge stored 0).
- B-F3: `exlogRowVolume` reads the longer of `sets` / `sets_detail`, as `WorkoutReadService.perSetList`.
- B-F4: `exercise_volume_hand_fold_ban_test.dart` (no weight x reps product under `lib/` outside the rule file, exact
  allowlist with reasons); reader-level stored-vs-sets, receipt and merge tests; Train's live total
  (`liveVolumeKg`) moved onto `volumeOfSetMaps`.
- B-F5: `WorkoutRepository.getWeeklyVolume`, `_getWeekStart` and `WeeklyVolumeBar` had no caller: deleted.
- C-F1..C-F6: the registry's edit-sheet note, the manifest (receipt, Train, ban test, `sets_detail`), the
  `lib/features/train/CLAUDE.md` cites, the doc comment, this file's budget sentence.

Fold mutations (each applied by an exact single replace, file restored from a copy, sha256 checked; the failing test
named):
- Dart: the receipt back to stored `volume_kg` (the receipt test); `sideVolume` back to `volume_kg ?? 0` (the merge
  test); `sets_detail` ignored, and `sets` first when non-empty (the `sets_detail` test, 2 mutants); a hand fold put
  back in the receipt and in `liveVolumeKg` (the ban test, 2 mutants). 6 of 6 red, 1 failing test each.
- Deno: bucket keys from parseable rows only (A-F1 test); the fold's catch rethrowing (A-F2 test); the 0 marked
  estimated (the `set_rows_volume_test.ts` case). 3 of 3 red, 1 failing test each.

## Live
- PR 417 merged 2026-12-03 (merge 00c72aec3; CI green on the head e6d994bab, sweeps ran).
- `ai-proxy` deployed 2026-12-03 about 22:25 IST from the tree equal to `origin/main` 00c72aec3 for
  `supabase/functions` (`emit_payload.js --auto`, `deploy_via_api.js`): version 128, `verify_jwt=false`, HTTP 201.
  Smoke POST answered the module's own 401 (the gateway does not answer for `verify_jwt=false`): booted. Rollback:
  `node .claude/deploy_via_api.js --rollback ai-proxy previous` (the previous payload is archived in the primary checkout, uncommitted, as
  `backups/edge_function_payloads/ai-proxy/v4_f0f4c3c.json`: `emit_payload.js` names it by the deploying checkout's
  HEAD at deploy time, f0f4c3c, not by the merge 00c72aec3; a2-i B-pass C-F3).
- No coach call was made with a user token (no test-account sign-in); the tool's output shapes are covered by the
  Deno tests above.
- The device half (the five writer folds, the receipt, both lifetime totals, Train's live total) reaches phones with
  the next app build.
