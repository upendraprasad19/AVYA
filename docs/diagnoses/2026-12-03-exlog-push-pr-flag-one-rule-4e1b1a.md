---
bug_id: 4e1b1a
date: 2026-12-03
batch: coach-parity-l4e-i-b1
status: fixed
blast_radius: account
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The cloud
  workout_log_exercises.is_pr flag, which the hourly PR push, the bad-sleep callout, the weekly report,
  future-prediction's lift trend and the coach's getExerciseHistory / getProgressSummary read, was the device's
  stored flag. That flag is written by WorkoutWriteService._rescanPrFor: weight only, dated by the `date` field only,
  against strictly earlier days. The app's own PR (loadAllExercisePRs, Home and Train) values a row by its logging
  type (best set reps for bodyweight, seconds for timed, km or seconds for cardio) and dates it by the restore's day
  rule. So a bodyweight, timed or cardio PR, or a row with no `date`, was flagged by a second rule: a first push-up
  log was pushed `is_pr: false`, and a later, lower log could stay `true`.
concept: >
  A second derivation of what the app already decides (the initiative's class, founder ruling (c)). The fix computes
  the flag the push sends from the app's rule at push time, from one snapshot of the box, and keeps it convergent
  under a concurrent restore or overlapping passes without any lock.
sot_registry_entry: >
  exlog_push_pr_flag (new concept): writers _syncExerciseLogs / _buildExlogPushBundle with the rule prFlagsOf and the
  twin OR exlogTwinPrFlags; readers the server consumers of the cloud flag. sync_exercise_log_payload_hash_index gains
  the tracker, the follow-up (_runExlogFollowUp) and the contested force-push.
writers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "_syncExerciseLogs — the snapshot, the flags, the tracker", line: 561 }
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "prFlagsOf — the app's PR rule per row", line: 32 }
  - { file: lib/core/services/sync/exlog_push_rules.dart, method: "exlogTwinPrFlags — the OR over the reader's twin key", line: 92 }
  - { file: lib/core/services/workout_read_service.dart, method: "keyedExlogRows — the keyed snapshot walk", line: 367 }
  - { file: lib/core/services/workout_write_service.dart, method: "_rescanPrFor — the device's stored flag (unchanged in b1)", line: 479 }
readers:
  - { file: supabase/functions/_shared/recent_prs.ts, method: "recentLivePrs — pr-detection and i-see-you-callout", line: 22 }
  - { file: supabase/functions/weekly-report/index.ts, method: "handler — the week's PR list", line: 328 }
  - { file: supabase/functions/future-prediction/index.ts, method: "isLiftTrendPr", line: 16 }
  - { file: supabase/functions/_shared/tools/progress/getExerciseHistory.ts, method: "handler — prCount", line: 125 }
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method: "handler — PR days", line: 139 }
hive_key_prefix: exlog_ (read only; the push's index key sync_exlog_payload_hash_index is unchanged)
hive_key_formula: unchanged (WorkoutWriteService.exlogKey).
sync_methods: [_syncExerciseLogs, _runExlogFollowUp]
restore_methods: [_restoreExerciseLogs]
cloud_table: workout_log_exercises (no schema change)
cloud_columns: [is_pr]
contract_test_path: test/sync/exlog_push_pr_flag_behavioral_test.dart
related_bugs: [4e1a7c, f3d2a7, a8c4e5, 7b3e9d]
recurrence: >
  The initiative's class, not a recurrence of a fixed bug. 4e1a7c (4e-i-a) made every server PR VALUE the app's;
  this piece makes the server's PR FLAG the app's. The convergence machinery reuses the SyncSkipIndex merge-on-commit
  of f3d2a7 / a8c4e5 (overlapping passes keep each other's confirmations) and its forcePushKeys.
ist_handling: >
  The rule's day is exercisePrDayOfRow (the app's IST day rule). The twin OR's pushed day is exlogPushDayOf: `date`,
  else the key's day, else the IST date of created_at (istDateStr), the same day the bundle's workout_log_id is built
  from.
cross_account_guard: >
  Unchanged sinks (ownerChangedSince before the set upsert and in the index). The tracker is per user:
  SyncService._onUserChanged replaces it as its FIRST statement, a pass reads it before its drain, and a follow-up
  fires only while its tracker is still the current one (identical), so old-user work never owes the new user a pass.
provider_invalidations: none (push only; no device reader changes in b1).
telemetry_op_types: >
  Unchanged failure op types (upsert_exercise_log, upsert_workout_log_sets). New non-fatal reason
  sync_exlog_follow_up (a follow-up that failed to fire or to run; Crashlytics, and the server post for a run
  failure).
forbidden_patterns_checked: >
  No lock, slot, epoch or timeout in the push (round 5-7 decisions); no `.upsert(` outside a pushIfChanged closure (G1);
  no read of the device's stored is_pr on the ON path; no SyncService construction in the shared test teardown
  helpers (the state lives in the pure static ExlogPushState). No user id or score in the repo (public).
proposed_fix: >
  (1) prFlagsOf (pure) and keyedExlogRows. (2) exlogTwinPrFlags / exlogPushDayOf. (3) ExlogPushTracker and
  ExlogPushState. (4) _syncExerciseLogs: one snapshot, the rule's flags, skip on a live restore, stop between rows when
  restoreSeq moved, push the snapshot content, contest by attempt, recontest on an unfinished loop, fire the follow-up
  at the last exit. (5) _restoreExerciseLogs: enter after its fetches, mark dirty when a row was processed, exit and
  fire in a finally; fingerprint the cloud's flag. (6) Kill switch disable_exlog_push_pr_rule.
regression_test_planned: >
  test/sync/exlog_push_pr_flag_behavioral_test.dart (rows 1-22 of the plan); test/train/exercise_pr_flags_test.dart;
  test/contracts/pr_flag_one_rule_behavioral_test.dart; test/sync/exlog_push_tracker_test.dart;
  test/sync/exlog_twin_pr_flags_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "sync_workout.dart push and restore, exercise_pr_flags.dart, exlog_push_tracker.dart, exlog_push_rules.dart, workout_read_service.dart; flutter analyze clean; the push behavioral test green (34 cases)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No Hive write added; the push reads one snapshot of the exlog_ rows; the stored is_pr is untouched (b2/b3)." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "is_pr is a live column of workout_log_exercises (backups/live_schema_columns.json); expectWritesMatchLiveSchema unchanged." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change by this batch; the first pass after the update re-pushes each row whose rule flag differs from its stored flag, once (pre-launch: test accounts only)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed; the readers are 4e-i-a's, live." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "pr-detection's hourly read takes the flag as pushed; its window never re-reads an old row (a flag-only re-push keeps completed_at)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy touched; the push uses the user's own client as before." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "OneSignal pushes are decided by pr-detection, unchanged." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The twin OR groups by the server reader's key (pushed day, lower(exercise_id), untrimmed: liveSummaryRows); twin cases in exlog_twin_pr_flags_test.dart and rows 20/20b." }
impact_analysis: >
  Account tier (the exercise-log push). Every server reader of the cloud PR flag now agrees with the app's PR card. The
  device's own flag and its readers are unchanged (b2, b3). OFF (configBox disable_exlog_push_pr_rule) restores
  today's loop byte for byte. Rollback: the switch, or revert the merge.
---

# The exercise-log push sends the app's PR rule (OI-538 Landing 4e-i-b1)

## What was wrong
See the symptom. In one line: the cloud's `is_pr` came from a weight-only device rescan, where the app's PR is valued
by the exercise's type.

## The fix
- **The rule** (`prFlagsOf`, pure): per name, a dated row is a PR when it beats every earlier day, reaches the
  undated rows' best, and is its day's best (the first walked on a tie). Undated rows are never PR. Pinned against
  the app's `loadAllExercisePRs` by a 300-history oracle (`pr_flag_one_rule_behavioral_test.dart`).
- **The push** reads the box once, computes the flags, ORs them over the server reader's twin key and pushes the
  snapshot's content with the snapshot's flag.
- **Convergence without a lock** (`ExlogPushTracker`): see `docs/architecture/sync.md`. A pass that meets a restore
  skips, one that sees a restore enter stops between rows, overlap and touched rows leave a debt, and the last exit
  fires one exercise-log-only follow-up that force-pushes the contested keys.
- **The restore** enters the tracker after its fetches and fingerprints the cloud's flag, so the follow-up re-pushes
  a restored row only when the rule disagrees with the cloud.
- **Kill switch** `disable_exlog_push_pr_rule`.

## Stated
- Rows dated by their key rather than by `created_at`, and malformed dates, follow the app's day rule; a row with no
  `date`, a key day D and `created_at` on D0 is ruled on D0 but pushed under D (K10). If it is the PR on D0, the OR
  also flags its twin on D.
- A non-String `exercise_name` is no name (the app's walk would throw on it): the row is `false`.
- Twin rows still share one cloud row's CONTENT (OI-567, b2 scope); b1 makes the FLAG agree.
- `ExlogKeyMigrator` and the heal rewrite exlog keys without the tracker; they rely on the trailing
  `syncWorkoutData()` their callers fire, as before.
- One-time cost: on the first pass after the update, each row whose rule flag differs from its stored flag re-pushes
  once, keeping its `completed_at`.
- Attempt versus confirmed contest has no distinguishing case (round 9 L2); contest-by-attempt stays because a skip
  must never contest (row 18).

## Mutations
Each mutant was applied by a script that refuses a text matching 0 or 2+ places, the file restored after each run;
no mutant failed to compile. Push behavioral file (29 tests at the time):
- **Red, with the row each targets:** M1 the ON path pushes the stored flag (16 red); M3 the start-of-pass restore
  skip dropped (row 3); M4 the in-loop seq check removed (rows 4, 4b); M6 dirty only on puts (rows 6, 22); M7 the
  restore fingerprints a rule-like flag (rows 5, 7); M7b the restore never fires (10 red); M8b `notePushed` never
  contests (rows 8, 13, 14, 14b, 17, 18); M9 the loop reads the live box, not the snapshot (row 9); M10 `containsKey`
  dropped (row 10); M11 `identical` dropped (row 11); M12 the OFF restore enters the tracker (row 12); M13 the
  finally's recontest dropped (rows 13, 14, 14b); M14 an ordinary exit does not claim a contested-only debt (rows 14,
  14b); M14b a follow-up's own exit claims it (rows 14, 14b); M15 the tracker read after the drain (row 15); M18
  contest on `pushIfChanged == true` (row 18); M20 the twin OR dropped (rows 20, 20b); M21 the null-session
  `markDirty` dropped (row 21); M22 the restore exits only on success (row 22).
- **Red by non-termination:** M5 (firing while a restore is live: rows 3, 4, 5 red, then an endless follow-up chain),
  M8a (`forcePush` not passed: row 8 waits for the follow-up's force-push that never comes; the hold waits are now
  bounded at 20 s), M17 (`takeFollowUp` claims while an entry is live: rows 3, 4, 4b, 5 red, then a loop). Each run
  was stopped by hand after its reds.
- **Survived (equivalent, argued): M9b, overlap no longer marks the tracker dirty.** A stale push that the overlap
  debt would repair needs the row to have changed after the stale snapshot; the pass that pushes the changed row does
  so while the stale pass is live, so the row is already contested and the force-push repairs it. The overlap debt is
  kept as a second path (cheap); named here for the B-pass.

Round 10 (the cost fold and seat M's folds), each red by exactly the case written for it: N1 the post-rule owner
guard removed (row 23d: a closed-box throw); N2 `restoreSeq` read after the pause (row 23a); N3 a microtask-only
default pause (the timer-canary unit case); N4 the per-row guard removed (the malformed-row unit case); N5 the push
reads the live box after the pause (row 9); the row-loop yield removed (row 24). Seat N's pins: the yield's owner
check removed (row 24b), a yield only at index 25 (rows 24, 24c), the stride 100 (rows 24, 24b), the OFF loop yielding
(row 24c, a presence pin), the post-snapshot pause removed (row 23e), the in-group pause removed (the 600-row unit
case).

## Cost
VPS (aarch64, 4 cores), 2,000 synthetic rows over 10 names, JIT test runner, steady state; the 5x factor is the
plan's phone estimate.
- One ON snapshot plus the rule, before the fold: 15.4 ms in one block (about 77 ms on the phone estimate), over the
  plan's 50 ms bar, so the plan came back (round 10).
- The whole steady-state pass (every row fingerprint-skipped), as the longest gap a 1 ms timer sees: today's loop
  (kill switch OFF) about 198-205 ms; ON before the fold about 211 ms. A fingerprint skip completes on a microtask, so
  today's loop never yields: a pre-existing block, which the ON path now breaks up.
- After the round-10 folds (a pause after the copy, pauses between the rule's groups and every 250 rows inside one,
  a yield every 25 loop rows): the longest ON gap is 6.4 ms median / 8.2 ms max over 10 names and 7.6 / 9.1 ms for one
  name (about 32-45 ms on the phone estimate). OFF is unchanged by design (the kill switch keeps today's loop).
- Not measured: a pushing first pass (each push awaits the network), the index constructor and `commit` (pre-existing
  linear map copies), histories far above 2,000 rows (the copy is about 2.7 ms per 1,000 rows here).
