---
bug_id: b3e1a7
date: 2026-12-03
batch: coach-parity-l4e-i-b3-i
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538 Landing 4e-i-b3-i, ruling (c): one rule for the coach, the pushes and the app), not reported
  by a user. Two device readers still computed "a new personal record" with their own rule instead of the app's one
  PR rule (`prFlagsOf` / `prFlagDetailsOf`, the rule behind the PR list, the receipt, the Train rows and the push).
  (1) The FINISH banner ("NEW PERSONAL RECORDS!", `ActiveWorkoutNotifier._persistCompletionWrites`,
  `train_provider.dart:2495-2613` before the fix) compared the session's checked sets with three maps built over every
  exercise-log row not dated today: weight types by max weight, `bodyweight_reps` by max reps, every other type never;
  a same-day coach log or an earlier same-day session was ignored, so a second same-day session re-announced the
  day's record, and a record set by the coach earlier today was announced again by Train. (2) The badge count
  (`BadgeService.countBeatenPrs`, `badge_service.dart:92-122` before) counted every row whose best per-set WEIGHT beat
  the strictly earlier days: weight only, two rows of one day both counted, a row whose date does not parse counted as
  dated, and undated rows were ignored (the PR list counts them).
concept: >
  The banner and the badge read the app's one PR rule. Two questions of one walk: `isPr` (the row is its name's
  record for its day, by the PR list's rule) and `beaten` (an isPr row strictly above what the PR list showed before
  its day). Every PR count means `isPr` (receipt, Train rows, PR list, coach total_prs, server pr_count, the push);
  only the badge unlock and the banner (a record RAISED) use `beaten`.
sot_registry_entry: exlog_rows_read_path
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise — the exlog row (merged per name per IST day)", line: 140 }
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "_PrFlagsRun.flagGroupSteps — the one walk, now with the details sinks", line: 232 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method: "_persistCompletionWrites — before/after snapshots -> finishPrLines -> detectedPRs", line: 2507 }
  - { file: lib/features/train/services/finish_pr_lines.dart, method: "finishPrLines — the banner's lines", line: 23 }
  - { file: lib/core/services/badge_service.dart, method: "countBeatenPrs — the rule's beaten rows", line: 101 }
  - { file: lib/features/train/screens/active_workout/completion_sheet.dart, method: "the NEW PERSONAL RECORDS! card reads detectedPRs", line: 12 }
hive_key_prefix: exlog_
hive_key_formula: >
  Unchanged: exlogKey(date, name) = exlog_<istDateStr(date)>_<first 8 hex of UUID-v5(name.toLowerCase().trim())>;
  the walk groups by exercisePrNameKey (the same normalisation).
sync_methods: [none changed (the push already uses prFlagsOf, unchanged output)]
restore_methods: [none changed]
cloud_table: null
cloud_columns: null
contract_test_path: test/contracts/finish_pr_banner_one_rule_behavioral_test.dart
related_bugs: [4e2a1d, 4e1b1a, 81c4e2, b2b6c1]
recurrence: >
  Same family as the initiative's "two derivations of one value" class: 4e2a1d (b2a-i) moved the receipt, the Train
  rows and the preview sheet to the rule and stated the banner "until b3"; 4e1b1a (b1) put the rule on the push. 81c4e2
  made these two readers walk every exlog key (no `type` filter) and gave the badge its strictly-earlier rule; that
  rule is now the walk's own. Not a recurrence of a fixed bug: the two readers predate the one rule.
ist_handling: >
  The day is the rule's `exercisePrDayOfRow` (the PR reader's own parse of `date`, IST day keys), not the raw string;
  a date that does not parse is undated (raises the bar, never counted or flagged). The session date is
  `resolveSessionDate` (unchanged).
cross_account_guard: >
  The before-snapshot is read synchronously before the first await (the session owner's box). The after-snapshot is
  read only when `HiveUserSession.currentOwnerFullId` still equals the owner captured at the start, with no await
  between the check and the read, and the owner is checked again after both walks; an account switch during the saves
  or during a walk gives no lines (tested through debugBeforeMarkGate and inside the seam).
provider_invalidations: >
  None new (completeWorkout's existing invalidations; the PR list in _persistCompletion's finally).
telemetry_op_types: >
  failure: finish_pr_scan_failed (ErrorTelemetry.logEvent; the before or the after scan threw; no banner, the
  completion goes on).
forbidden_patterns_checked: >
  No `is_pr` read added (the rule computes from the rows); no second PR rule (both readers call prFlagDetailsOf /
  prFlagDetailsOfYielding); prFlagsOf's output unchanged (oracle test); no user id or score in the repo (public).
proposed_fix: >
  (1) The one walk gains details-only sinks (name key, day, the earlier best's key: the dated best when it reaches the
  undated floor, else the floor's row) and `PrFlag.earlierBest` / `beaten` / `nameKey` / `day`; a yielding details
  variant. (2) `countBeatenPrs(keyedRows)` = the number of `beaten` flags; checkAll passes keyedExlogRows. (3) The
  FINISH banner = `finishPrLines(before, after, saved)` per (name key, day): the after-flag of that day is beaten and
  not already the day's record at the same or a higher value in the same unit before the session (P4); the "was" part
  only in one unit; a value the PR list cannot print gives no line.
regression_test_planned: >
  test/train/exercise_pr_flags_earlier_best_test.dart; test/train/finish_pr_lines_test.dart;
  test/contracts/finish_pr_banner_one_rule_behavioral_test.dart; test/contracts/exlog_type_filter_reader_drift_behavioral_test.dart (repointed).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "banner and badge read prFlagDetailsOf; 63 targeted tests green (12 walk, 13 lines, 8 banner end to end, 30 drift incl. repointed badge and banner cases); test/contracts/log_exercise_flip_behavioral_test.dart (a box that cannot be read still fails the completion) green; flutter analyze clean on the touched code; mutants below." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read-only change: no Hive write added or changed; the rows the readers walk are the ones logExercise writes (merged per name per IST day)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No cloud read or write." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No cloud read or write." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function change; morning-alert's PR line (S7) was already done in b2a-ii (message.ts recentPrLine)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The push's is_pr is prFlagsOf, whose output is unchanged (oracle test: details isPr == prFlagsOf for every key); the badge and banner now agree with it by construction." }
impact_analysis: >
  Platform tier (exercise_pr_flags.dart, the push rule's file; badge_service.dart is account, train_provider.dart and
  finish_pr_lines.dart feature). Banner: new strings in the PR list's format (`110 kg (was 100 kg)`), every logging
  type, no re-announce on a second same-day session or after a coach log, no line for a first-ever log. Badge: non-weight
  records count; firstPr / prs5 unlock one way, so a test account may unlock on the next checkAll (pre-launch). No
  kill switch (two display readers, no write); rollback = revert the merge.
---

# The FINISH banner and the badge read the one PR rule (OI-538 Landing 4e-i-b3-i)

## What was wrong
See the symptom. Writer: `logExercise` (one row per name per IST day, sets merged). Readers: the banner's three maps
and per-exercise loop (`train_provider.dart`), and `countBeatenPrs` (`badge_service.dart`), each with its own rule.

## The fix
1. `exercise_pr_flags.dart`: the details run (`prFlagDetailsOf`, new `prFlagDetailsOfYielding`) records each valued
   row's name key and day, and for each flagged row the key of the earlier best: the best row of the strictly earlier
   days when it is at least the largest undated row (the dated row wins a tie), else that undated row. `PrFlag` gains
   `nameKey`, `day`, `earlierBest`, `earlierBestText` and `beaten` (`isPr && earlierBest != null && value >
   earlierBest`). The push's walk allocates nothing new and its output is unchanged.
2. `badge_service.dart`: `countBeatenPrs(keyedRows)` counts `beaten`; `checkAll` passes `keyedExlogRows(box).toList()`.
3. `train_provider.dart`: the old maps and loop are deleted. A row snapshot is taken synchronously at FINISH start,
   before the first await and outside any try (an unreadable box fails the completion before any write, as before);
   each successful save adds `(logKey, exercise.name)`; after the bookkeeping, if the owner is unchanged, a second
   snapshot is read and BOTH are walked (`debugFinishPrScan`, production `prFlagDetailsOfYielding`), then the owner is
   checked again and `finishPrLines` gives the lines. Any throw in the walks: no banner, one `finish_pr_scan_failed`
   (a throwing before-walk skips the after-walk).
4. `finish_pr_lines.dart` (new, pure): per (name key, day) of the saved rows, once, in session order: the day's
   flagged row after the session must be `beaten`; P4 skips it when the day's flagged row before the session had the
   same unit and a value at least as high; the line is `<name trimmed>: <text>` plus ` (was <earlier>)` when both are
   in one unit and printable; no line when the value cannot be printed.

## Measured
On this VPS (test VM, warmed), a 3,000-row box (four lifts, 750 days, three sets a row): the new badge walk 22-30 ms
against 49-152 ms for the old `countBeatenPrs` on the same rows (both count 156). The banner's walk is over 16 ms, so
its two scans use the yielding variant over synchronous snapshots (plan v1.2 rule). CI pins a 2,000 ms ceiling for two
synchronous walks and for two yielding walks of that box (an order-of-magnitude guard: measured 107-125 ms alone,
471 ms synchronous and 327 ms yielding with other test files running).

## Stated (CLAUDE.md 1: every account is a test account)
- One rule, two questions: the receipt (and every PR count) lists rows that ARE a PR, first-ever logs included; the
  banner and the badge count records RAISED. A first-ever log is on the receipt, not the banner.
- The banner's "mirror" case (an earlier day 100 kg, a coach log of 110 kg earlier today, a session at 105 kg) shows
  no line: the day's record was already 110. The old banner printed `105.0kg (was 100.0kg)`.
- A cardio exercise's first km makes every km-less row of that name valueless (the PR list's rule): no banner line
  then, and the badge count can drop (unlocks are one-way).
- Mixed types compare raw (as the PR list does); the "was" part is printed only in one unit.
- The `fromActiveWorkout` fallback receipt (only when Hive lacks the session's rows) prints the banner's lines.
- A multi-set row with no `sets[]` has no value under the rule (the old `Dip` average fallback is gone).

## Mutation proof (rule 21)
16 mutants, each applied once (count checked), run against the files that cover it, restored from a copy with a
sha256 check; a compile error is not counted. All 16 RED:
M1 `beaten` = `isPr` (21 failing); M2 the undated floor wins a tie with the dated best (1); M3 the earlier key read
after the dated key moves, i.e. the row's own day (5); M4 the floor's row ignored (3); M5 P4 dropped (5); M6 P4 `<=`
to `<` (5); M7 P4 by the saved key instead of (name, day) (2); M8 P4's unit check dropped (1); M9 "was" by
`statedUnit` (2); M10 the non-printable-value guard removed (1); M11 the (name, day) dedup removed (1); M12 the owner
guard removed (1); M13 a failed before-scan treated as "nothing before" (1); M14 the after-scan's catch rethrows (1);
M15 the badge counts `isPr` (14); M16 the before-scan's result dropped (10). Runner:
scratch `b3i_mutate.py` (not committed). A first run mis-classified failing tests as compile errors (its pattern
matched the `loading ... [E]` line every failing file prints); it was stopped, the one file it left mutated was
restored from its copy (sha256 equal), and the classifier was fixed before the run above.

## B-pass (PR 414) and its fold
Three fresh seats on `e40cf1505` (review `docs/reviews/l4e1b3-badge-banner-bpass.md`, closure
`docs/audit/l4e1b3-badge-banner.closure.yaml`, 16 findings). The one P1 (seat A1): the before-snapshot read sat
inside the banner's catch, so an unreadable box no longer failed the completion before any write; the existing
`log_exercise_flip_behavioral_test.dart` "completeWorkout throws (no Hive)" went red when run. Fold: the read is
outside any try again; both walks run after the saves (no await before the save loop, A2); the owner is checked again
after both walks (A4); four survivors of seat B's 16 mutants got tests (a middle day below the running best, one name
flagged on two days, a write queued as a microtask is not in the before-snapshot, the yield cadence); records (C1-C6:
counts and five pre-existing cites into `train_provider.dart`). The cost ceiling went from 500 ms to 2,000 ms (it
flaked at 471-568 ms under load; it guards an order of magnitude).

Final table on the fold's code (the same runner, anchors re-pointed where the fold moved the code): all 22 RED.
M1 (21 failing), M2 (1), M3 (6), M4 (3), M5 (5), M6 (5), M7 (2), M8 (1), M9 (2), M10 (1), M11 (1), M12 the first
owner guard removed (1), M13 a throwing before-walk still runs the after-walk (1), M14 the catch around the walks
rethrows (2), M15 (14), M16 the before-walk reads the after-snapshot (8); F1 the dated best key moves on a
non-improving day (1), F2 the day dropped from the (name, day) key (1), F3 the before-snapshot read after an await (1),
F4 no pause inside a group (1), F5 the snapshot read inside a swallowing try (2, incl. the flip test), F6 the owner not
re-checked after the walks (1).

