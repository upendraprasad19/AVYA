---
bug_id: 4b8d2e
date: 2026-12-03
batch: coach-parity-l4e-i-b2a-ii
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The AI coach's snapshot read a
  logged row's PR state from the stored `log['is_pr']` (a weight-only, write-time rescan): `today_workout` /
  `yesterday_workout.exercises[].is_pr`, `pr_timeline_summary` (three whole-box walks a build), the top-level
  `recent_pr_exercise` / `recent_pr_weight`, and `exercise_history` (`getExercisePRHistory`: weight only, the SUM of
  reps, the OLDEST 20 days, substring names, `DateTime.now()`). The app's PR card, the device readers (b2a-i) and the
  cloud flag (b1) use the one rule (`prFlagDetailsOf`), so the coach could praise a lift the app does not call a PR,
  miss a first push-up or run, and price a PR by a summed rep count. The free morning push named the snapshot's
  `recent_pr_exercise` with its `recent_pr_weight` "kg" for any PR, of any age.
concept: >
  A second derivation of what the app already decides (the initiative's class, founder ruling (c): one rule for
  coach, pushes and app). The coach's PR reads now go through the device rule, built once per snapshot; the morning
  push reads the summary's newest entry, one value, inside a 7-day window ending yesterday.
sot_registry_entry: device_pr_rule_readers, exercise_personal_records
writers:
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "prFlagDetailsOf — the rule's per-row details (unchanged, b2a-i)", line: 107 }
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "exercisePrRepsAtValue — reps at the PR value (new)", line: 216 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_snapshotPrFlags — the one rule read per buildAiContext", line: 1728 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_rulePrTimelineSummary — pr_timeline_summary ON", line: 1772 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_buildWorkoutSnapshotForDate / snapshotLoggedExercise(isPr:)", line: 1182 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_topLevelRecentPrField(field, summary)", line: 1155 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "enrichContextForQuery -> _ruleExerciseHistory", line: 1830 }
  - { file: supabase/functions/morning-alert/message.ts, method: "recentPrLine — the free push's PR line", line: 22 }
hive_key_prefix: exlog_ (read only)
hive_key_formula: unchanged (WorkoutWriteService.exlogKey); the snapshot rows key the rule by the exercise_log_index entry's key.
sync_methods: [pushSnapshot (unchanged; carries the new pr_timeline_summary entry shape)]
restore_methods: []
cloud_table: user_daily_snapshots (snapshot_json, read by morning-alert)
cloud_columns: [snapshot_json]
contract_test_path: test/contracts/device_pr_rule_coach_readers_behavioral_test.dart
related_bugs: [4e2a1d, 4e1b1a, 4e1a7c, c7d4e2]
recurrence: >
  The initiative's class, not a recurrence of a fixed bug. 4e2a1d (b2a-i) moved the device UI readers onto the rule;
  this piece moves the coach snapshot and the morning push. c7d4e2 (Landing 3b) is the same "the coach reads the
  screen's own function" move for the other numbers.
ist_handling: >
  A row's day is exercisePrDayOfRow (the app's IST day rule). exercise_history's window is
  `istDateStr(nowWall().subtract(90 days))` (the wall-clock seam, never DateTime.now(), OI-494), pinned at 18:31 and
  00:01 IST. The push's window is [addDaysToKey(yesterdayIST, -6), yesterdayIST] with round-trip-valid day keys.
cross_account_guard: >
  Unchanged: buildAiContext reads the user-scoped boxes it already read; an unreadable box gives
  DevicePrFlags.unavailable (today's code).
provider_invalidations: >
  None. The builder is synchronous and builds its DevicePrFlags directly (no provider read); it runs per chat send and
  per snapshot push.
telemetry_op_types: >
  None new (debugPrint on the two fallbacks, as the file's other blocks).
forbidden_patterns_checked: >
  No DateTime.now() in a day window; no `log['is_pr']` read on the ON path; no jsonEncode of a non-finite number;
  no new top-level snapshot key (the server merges pushes key by key); no user id or score in the repo (public).
proposed_fix: >
  (1) _snapshotPrFlags: the rule once per build, unavailable when off or unreadable. (2) The rows take isPr from the
  rule by Hive key. (3) pr_timeline_summary from the rule's flagged rows, built once, feeding the two top-level keys;
  a throw falls back to the old walk. (4) exercise_history by the rule over the matched name keys. (5)
  exercisePrRepsAtValue. (6) recentPrLine in morning-alert. (7) Non-finite guards (below).
regression_test_planned: >
  test/contracts/device_pr_rule_coach_readers_behavioral_test.dart; supabase/functions/morning-alert/index_test.ts
  (recentPrLine / generateFreeAlert); supabase/functions/morning-alert/handler_test.ts (the wiring case).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "The builder's PR reads, exercisePrRepsAtValue, formattedValue and aggregateDistanceKm totality; flutter analyze clean; the coach readers suite and the repointed pins green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No Hive write added; the stored is_pr is still written by the rescans (b3 removes them) and is the OFF path's read." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "user_daily_snapshots.snapshot_json carries the new recent_prs entry shape after the next app build's push; old builds' entries have no text, so no PR line (every account is a test account)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "morning-alert redeployed after the merge; see Live." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "morning-alert's next cron_call_log run after the deploy; see Live." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None (OneSignal path unchanged)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "docs/snapshot_contract.yaml: pr_timeline_summary gains its morning-alert reader; the recent_pr_* orphan cites retired; handler_test wires a stored snapshot to the stored alert text." }
impact_analysis: >
  Platform tier (exercise_pr_flags.dart, workout_read_service.dart, morning-alert). The coach's PR facts and the
  morning push's PR line now agree with the app's PR card. OFF (configBox disable_device_pr_rule) runs today's snapshot
  reads byte for byte; the push has no OFF (an old snapshot entry gives no line). Rollback: the switch for the app,
  the saved payload for morning-alert, or revert the merge.
---

# The coach's PR reads and the morning push's PR line follow the one rule (OI-538 Landing 4e-i-b2a-ii)

## What was wrong
See the symptom. The snapshot had its own PR derivation (the stored flag, three times per build), and
`exercise_history` a fourth (weight-only, oldest-first, summed reps). The push printed `(<weight>kg)` for a PR of any
type and any age.

## The fix
- **Registry:** `device_pr_rule_readers` gains the coach readers (`ai_snapshot_builder.dart`: the rows, the PR
  summary and its top-level fields, the exercise history) and the server reader (`morning-alert/message.ts`
  `recentPrLine`); `exercise_personal_records` notes the snapshot.
- **One rule read** (`_snapshotPrFlags`): `SyncFlags.devicePrRuleEnabled`, then `DevicePrFlags(byKey:
  prFlagDetailsOf(keyedExlogRows(box)))` in a try; off or a throw gives `DevicePrFlags.unavailable` and every reader
  runs today's code. Built once in `buildAiContext` and passed down.
- **Rows:** `snapshotLoggedExercise(isPr:)`; ON, the rule's answer for the index entry's key (false for a key the rule
  did not see, never the stored flag); OFF null = the stored flag.
- **`pr_timeline_summary`:** ON, per name key the flagged row with the newest day, `{exercise, set_date, pr_value,
  pr_unit, text, weight, reps}`, day desc then name key, at most 5; `total_prs` = the rule's flagged count. A throw
  falls back to the old walk for that build. Built once; `recent_pr_exercise` / `recent_pr_weight` read it.
- **`exercise_history`:** ON, the exact name key if the box holds it, else every name key containing the detected
  name; the rule runs over those rows only (`prFlagDetailsOf` groups by name, so each group answers as the whole-box
  run, pinned with a cardio km mix); per day the best valued row; 91 calendar days by `nowWall()`; newest 10 days per
  name, then day desc / name key asc, 20 in all. OFF: `getExercisePRHistory` verbatim.
- **`exercisePrRepsAtValue`:** weighted types only; the most reps at exactly the value; a single-set row with no
  `sets[]` reads `reps_completed`; else null (never a sum).
- **morning-alert `recentPrLine`:** `pr_timeline_summary.recent_prs[0]` (one value: the shallow merge replaces it
  whole, so its fields come from one push), `exercise` and `text` cleaned by `sanitizeIdentifier`, `set_date` a
  round-trip-valid day inside the 7 days ending `yesterdayIST`; `generateFreeAlert`'s fourth argument is optional
  (absent = no line). The line states the PR's own text: `You hit a new PR on Bench Press (82.5 kg) recently!`.
- **Non-finite numbers** (found while building, same class as the plan's `top_set_weight_kg` guard; producers per
  4e2a1d: a 309-digit typed entry or a coach `1e999`): `ExercisePR.formattedValue` returned a throw for a non-finite
  value (Home's PR card and `personal_records` in EVERY coach build); it now prints `''` (the convention `PrFlag.text`
  already used). `WorkoutReadService.aggregateDistanceKm` threw in `round()` on a non-finite or overflowing distance,
  and `round()` clamped a finite sum past 9.2e18 to the int64 maximum; it is now exactly the server port's rule
  (`_shared/pr_value.ts`, ruling (c), B-pass seat A): a non-finite stored value is no value, the rounding is
  `Math.round`'s (`roundToDouble`), and an overflowing sum is Infinity on both sides (pinned in the Dart test and in
  `_shared/pr_value_test.ts`; no server change). The summary's `pr_value` / `weight` / `reps` and the history's
  `value` are null for a non-finite value; `top_set_weight_kg` and `distance_km` are omitted.

## Stated
- **Intended ON changes:** the coach's PR facts are the rule's (a first push-up, plank or run is a PR; a later lower
  weight is not); `recent_pr_weight` and `reps` are null for a non-weighted PR (OFF: 0 and `reps_completed`); reps are
  the most at the PR value, never a sum; `exercise_history` is the NEWEST 20 (today's was the oldest 20) with each
  type's own value and text; with an exact name key present ("squat"), substring siblings ("front squat") drop out; a
  name whose app PR is undated has no flagged row, so the coach shows no recent PR for it while Home's list does.
- **NaN:** `formattedValue` now prints `''` for NaN too (it printed `NaN kg`).
- **The push:** an old build's entry has no `text`, so no PR line until the new build pushes; a summary trimmed by
  `trimSnapshotToBudget` is `{total_prs}` (not in `trimKeepKeys`, the kept set is at 7,555 of 7,500 on the PO rank
  case), so no line that day; the newest PR with an empty text (a non-finite value) hides an older one.
- **The OFF path keeps its own hazards:** a stored `is_pr: true` row with a non-finite top-level `weight_kg` makes
  the old walk's `weight` non-finite and `jsonEncode` throw (pre-existing; the OFF path is deleted with the switch in
  b3).
- **Cost:** `buildAiContext` over 2,000 rows on the VPS: ON cold 97-106 ms, warm 65-70 ms; OFF cold 49-50 ms, warm
  48-49 ms (the file's cost case, two runs). The test's budget is 2,000 ms, absolute.

## Mutations
Mutation scripts (scratch `b2aii_mutate.py`, `ts_mutate.py`): each mutant is ONE replacement that must match exactly
once, the target suite run, then the file restored from a pre-mutation copy with a sha256 check (never `git
checkout`). The verdict counts a load failure separately; none occurred.

**Dart, 29 mutants, all red** (`device_pr_rule_coach_readers_behavioral_test.dart`):
- **Rule read / switch:** M18 `_snapshotPrFlags` ignores the switch (2 red, the OFF row and summary cases); M17
  `exercise_history` ignores the switch (the OFF history case).
- **Rows:** M1 `isPr` always null (3 red); M2 an index key the rule did not see reads `true` (first run GREEN: every
  `exlog_` key is in `byKey`, so `?? false` only decides an index entry whose key is not `exlog_`; the fixture
  `legacy_curl` was added, then red).
- **Summary:** M3 tie order on a day reversed; M4 the oldest flagged day kept; M5 `take(6)`; M6 the try removed (the
  `{1: 'x'}` row's copy throws out of the build); M7 `pr_value` not finite-guarded; M8 / M8b `weight` not limited to
  the weighted types / not finite-guarded; M9 `reps` null; M28 the top-level key read from the old walk; M29 unflagged
  rows walked.
- **Snapshot rows' numbers:** M10 `top_set_weight_kg` not finite-guarded (2 red).
- **`exercise_history`:** M11 the cutoff day excluded and M12 the cutoff on `DateTime.now()` (each red at 18:31 and
  00:01 IST); M13 always substring; M14 a same-day tie keeps the last walked; M15 `take(11)` per name; M16 name order
  reversed (2 red); M19 `value` not finite-guarded.
- **`exercisePrRepsAtValue`:** M20 the first set, not the most reps; M21 the single-set fallback at 3 sets (2 red);
  M22 any logging type (first run GREEN: the non-weighted fixture had no set at the value; the fixture now has one and
  a no-`sets[]` row for each of four types, then red); M23 a 0-rep set counted (first run GREEN; a 0-rep fixture was
  added, then red).
- **Totality:** M24 `formattedValue` guard removed (2 red); M25 / M26 / M27 `aggregateDistanceKm`'s per-set,
  overflow and top-level guards removed (each red).

**TypeScript, 12 mutants on `recentPrLine` / `generateFreeAlert`** (`supabase/functions/morning-alert/`): T1 no
round-trip day check, T2 `yesterdayIST` unchecked, T3 / T4 the window one day wider / narrower, T5 today allowed, T6
`text` optional, T7 the `there` fallback, T8 a non-String exercise accepted, T10 `maxLen` 80, T11 the date unchecked,
T12 `recent_pr_weight` back in the text: all red. T9 (`Array.isArray(summary)` removed) stayed GREEN and is
equivalent: a JSON array has no `recent_prs` property, so the next check refuses it; the clause was removed. The
handler wiring case (`handler_test.ts`) reddened with the fourth argument dropped at `index.ts:292`.

## B-pass (PR 410, three seats on `cd798d9ea`) and its fold
No P0, P1 or P2 from seats A (client) and C (server, contract docs); seat B (22 mutants, 4 green) reported two P2 and
three P3. Every finding is folded or closed in `docs/audit/l4e1b2-coach-readers.closure.yaml`:
- **A1** the Dart / TS distance divergence above (folded: parity; mutants M30 `round()` back, M31 the top-level finite
  check removed, M32 the snapshot's `distance_km` finite check removed, each red).
- **B1 (P2)** the push could name the LAST entry (`recent[recent.length - 1]` green): a two-entry case pins the first
  (T13 red). **B2** the 40-character text cap was unpinned (T14 red with a 100-character text).
- **B3 (P2)** `_snapshotPrFlags`'s catch could rethrow unseen. No box state makes ONLY the rule's read throw (a row
  with a non-String key breaks `loadAllExercisePRs` first, so the whole build fails before or after it either way), so
  the guard was extracted into the pure `snapshotPrFlagsOf(enabled:, build:)` and pinned with a throwing builder (M33
  rethrow red; M36 the switch ignored, 3 red).
- **B4** the same-day tie in the summary (`>= 0` to `> 0` green): pinned with two hand-built flagged rows of one name
  key on one day (M34 red). **B5** the reps fallback at exactly two sets (`<= 2` green): fixture added (M35 red).
- **C1** the handler's upper window edge: a PR dated today stores no line. C2 ("recently" for a 7-day window) and C3
  (the optional argument fails quiet, pinned at two and three arguments) need no change. A2 (the `isPr` doc paragraph
  after `@visibleForTesting`) moved.

## Live
- **Merged** PR #410 as `080cbf739` (2026-12-03).
- **Deployed** `morning-alert` v46 at 14:1x IST from a clean `git archive` of `origin/main` `080cbf739`
  (`emit_payload.js --auto` + `deploy_via_api.js`, `verify_jwt=false`, `--token-file`, `--yes`; `deno check` first).
  Smoke: the function's own 401 (the new import graph boots). The live bundle, fetched decoded after the deploy, equals
  `origin/main` file for file (20 of 20).
- **Rollback:** the previous live version v45 was byte-compared to `aa962aca0` (20 of 20) before the deploy; its
  payload is `backups/edge_function_payloads/morning-alert/v45_aa962ac.json`, and the rollback is
  `node .claude/deploy_via_api.js --rollback morning-alert aa962aca0 --yes` (then set `verify_jwt=false`: a git-SHA
  rollback reads it as true, deploy skill 6.13).
- **Dry run** (cron auth, `{"mode": "generate", "dry_run": true}`, through `net.http_post` with the job's own
  header): HTTP 200, `users_processed 3`, `free_alerts 3`, `errors 0`, `schedule_read_failed 0`,
  `nutrition_read_failed 0`, `would_write 3`; nothing written.
- **First real run:** the `morning_alert_generate` job (20:30 UTC, 02:00 IST 2026-12-04); its `cron_call_log` row is
  read after that time (recorded on the board row and in the project memory). Read 2026-12-04 02:22 IST: the
  `morning-alert` row started 02:00:04 IST, `status` success, HTTP 200, empty `error_summary` (the generate run on
  v46; no failed row since the deploy).
