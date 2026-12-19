---
bug_id: b3a2f7
date: 2026-12-03
batch: coach-parity-l4e-i-b3-ii-a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538 Landing 4e-i-b3-ii-a, ruling (c): one rule for the coach, the pushes and the app), not
  reported by a user. Five device readers still fell back to the exercise-log row's STORED `is_pr` flag, a second copy
  of the PR answer that its writers (logExercise's rescan, the edit rescan, the restore's copy of the cloud flag) set
  by their own rule and that can disagree with the app's one PR rule (`prFlagsOf` / `prFlagDetailsOf`):
  `DevicePrFlags.isPrOf` for a key the provider had not seen or a row written after its build, and for `unavailable`
  (`device_pr_flags_provider.dart:73`); the workout receipt's PR lines with no flags or the rule off
  (`workout_receipt_card.dart:446`, `:496-507`); the coach snapshot's row `is_pr` (`ai_snapshot_builder.dart:1315`
  `isPr ?? log['is_pr']`) and its PR summary when the rule was off or threw (`_getPRTimelineSummary`, `:1913`); and the
  exercise-log push under its kill switch (`sync_workout.dart:674`). Two switches (`disable_device_pr_rule`,
  `disable_exlog_push_pr_rule`) existed only to run those stored-flag paths.
concept: >
  A row's PR state has ONE source: the app's PR rule over the device's rows. The stored `is_pr` is never read on the
  device; an unreadable rule claims nothing (no PR line, no `is_pr` key, no PR summary key), it never falls back to
  the stored flag.
sot_registry_entry: device_pr_rule_readers
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise -> _rescanPrFor (stored flag; b3-ii-b stops it)", line: 311 }
  - { file: lib/core/services/workout_write_service.dart, method: "_rescanAllPrsFor (edit / delete; b3-ii-b)", line: 1586 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs (copies the cloud flag; b3-ii-b)", line: 1198 }
readers:
  - { file: lib/features/home/providers/device_pr_flags_provider.dart, method: "DevicePrFlags.isPrOf (stored fallback removed)", line: 68 }
  - { file: lib/features/train/widgets/workout_receipt_card.dart, method: "fromExerciseLogs (stored line and OFF branch removed)", line: 485 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "snapshotLoggedExercise ('is_pr': ?isPr) and _prTimelineSummary (null, keys omitted)", line: 1315 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_syncExerciseLogs (the switch's stored-flag loop removed)", line: 561 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs fingerprint (now the CLOUD row's flag)", line: 1326 }
hive_key_prefix: exlog_
hive_key_formula: >
  Unchanged: exlogKey(date, name) = exlog_<istDateStr(date)>_<first 8 hex of UUID-v5(name.toLowerCase().trim())>.
sync_methods: [_syncExerciseLogs (OFF arms removed), _maybeFireExlogFollowUp (switch line removed)]
restore_methods: [_restoreExerciseLogs (always enters the tracker; fingerprint reads the cloud row)]
cloud_table: workout_log_exercises
cloud_columns: [is_pr]
contract_test_path: test/contracts/exlog_is_pr_read_ban_test.dart
related_bugs: [4e2a1d, 4e1b1a, 4b8d2e, b3e1a7]
recurrence: >
  Same family as the initiative's "two derivations of one value" class. 4e1b1a (b1) put the rule on the push and kept
  the stored flag behind its switch; 4e2a1d (b2a-i) and 4b8d2e (b2a-ii) moved the device and coach readers to the
  rule and kept the stored flag as the fallback for an unseen key, a newer row and the switch; b3e1a7 (b3-i) moved the
  banner and the badge. This landing removes the fallbacks those landings stated "until b3". Not a recurrence of a
  fixed bug.
ist_handling: >
  No date logic changed. The rule's own day parse (exercisePrDayOfRow) is unchanged.
cross_account_guard: >
  Unchanged: the push reads the tracker before any await and returns on an owner change after the rule and after
  each yield; the provider returns `unavailable` for '<anon>' and during a session wipe.
provider_invalidations: >
  None new. The provider still watches allExercisePRsProvider; every UI writer invalidates it (FINISH, the edit sheet,
  the coach log / move / chat draft, planned expansion, rollover, swap, graduation; a restore through
  restoreCompletedTickProvider; ExlogKeyMigrator runs before that tick).
telemetry_op_types: >
  None changed.
forbidden_patterns_checked: >
  The literal is_pr in lib/ (comments stripped) only on the allowlisted lines of exlog_is_pr_read_ban_test.dart
  (two payload / output keys, the cloud-row fingerprint, and the three writes b3-ii-b deletes). No user id or score
  in the repo (public).
proposed_fix: >
  A: isPrOf = the rule's answer or false. B: the receipt's lines come only from the rule (null / unavailable: none).
  C: snapshotPrFlagsOf has no switch; a row's is_pr is written only when the rule decided it ('is_pr': ?isPr); the PR
  summary is null when unavailable or on a throw and its three keys are emitted with `if (prSummary != null)`; the
  stored-flag walk, its reps helper and the OFF exercise-history reader are deleted. D: the push loop always enters
  the tracker and walks its snapshot (the skip-for-restore path still reaches the index commit); the restore loop
  always enters the tracker; its fingerprint reads the cloud row (`map['is_pr'] ?? false`, byte-identical today and
  safe once b3-ii-b stops copying the flag). E: both switches deleted (a stored value is ignored). F: the read ban.
regression_test_planned: >
  test/contracts/exlog_is_pr_read_ban_test.dart (new); test/contracts/device_pr_rule_readers_behavioral_test.dart,
  device_pr_rule_widget_readers_behavioral_test.dart, device_pr_rule_coach_readers_behavioral_test.dart,
  device_pr_rule_freshness_writers_behavioral_test.dart, test/sync/exlog_push_pr_flag_behavioral_test.dart (repointed
  and extended; listed below).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "flutter analyze --no-fatal-infos on the whole project: 0 warnings/errors; every test file naming a changed symbol or key run (list below); mutants below." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No Hive write added or changed in this landing (the stored flag is still written; b3-ii-b stops it). Readers only." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "The pushed is_pr is unchanged (the rule, as since b1; the switch was never set on a real account pre-launch)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "No Edge Function change. streak-guardian/index.ts:425 keeps a comment naming the deleted _getPRTimelineSummary: left untouched so the deployed source and the repo stay byte-identical (no redeploy for a comment)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "Snapshot: an unavailable rule omits pr_timeline_summary / recent_pr_* (top level, kept by mergeSnapshotJson's shallow spread) and each row's is_pr (today_workout is replaced whole); morning-alert recentPrLine refuses a missing summary; no server prompt names these keys." }
impact_analysis: >
  Platform tier (sync_workout.dart, sync_flags.dart). Behaviour with the rule readable is unchanged (the ON paths).
  Changes only where the stored flag was read: a row the provider has not seen or that was written after its build
  reads "not a PR" until the rebuild that every UI writer's invalidation brings (the PR list on the same screen is in
  the same state, so they agree); an unavailable rule (no session, a wipe, a throw) shows no PR line on the receipt,
  the day sheet and the completion sheet, and sends no PR keys to the coach. No kill switch left (two removed);
  rollback = revert the merge.
---

# No reader reads the stored PR flag (OI-538 Landing 4e-i-b3-ii-a)

> Written at the b3-ii-a commit (9cd0ccd46). Superseded at the PR 415 head by `b3b2c9` (b3-ii-b): no writer
> stores the flag either, and the ban's allowlist holds only the four permanent lines.

## What was wrong
See the symptom. The stored `is_pr` is written by its own rescans (`workout_write_service.dart:311`, `:1586`) and the
restore (`sync_workout.dart:1198`); five readers fell back to it. Plan: "4e-i-b3-ii split and 4e-i-b3-ii-a normative
spec, v1" to v1.3 in `docs/plans/2026-12-01-coach-parity-l4.md` (three review rounds).

## The fix
A to F as in `proposed_fix`. The push loop's restructure keeps every ON-path behaviour: the snapshot is a non-null
local filled on the walking path, the owner check after the rule runs only on that path (as `snapshot != null` did),
the skip-for-restore path still runs `liveExlogKeys` and `exlogIndex.commit`, and the `finally` still recontests,
exits and fires the follow-up. A test seam `AiSnapshotBuilder.debugPrFlagsBuildOverride` lets a whole
`buildAiContext` see an unavailable rule.

## Stated
- A row written after the provider's build, or never seen by it, reads "not a PR" until the next rebuild. Every UI
  writer invalidates the PR list right after its write. A FAILED restore that wrote rows does not (no heal, no tick):
  the PR list on the same screen is stale in the same way, so the flag agrees with the list shown.
- `unavailable` (no session, a wipe running, a build that threw) shows no PR line on the receipt, the day sheet and
  the completion sheet, where the stored flag showed one; Home watches and refreshes, the sheets read at the tap.
- The snapshot omits the PR keys when the rule is unavailable: the server keeps the day's last good top-level keys;
  `today_workout` rows simply lack `is_pr`.
- `getExercisePRHistory` and `prSetRepsForExlog` are deleted because their only caller (the OFF path) went; neither
  read `is_pr`. Their test `test/ai_coach/pr_snapshot_uses_pr_set_reps_test.dart` is deleted with them (the rule's
  reps are `exercisePrRepsAtValue`, pinned in device_pr_rule_coach_readers).

## Tests changed (each file)
- `device_pr_rule_readers_behavioral_test.dart`: the switch case becomes "a stored value is ignored"; "written after
  the build", "unseen key" and "unavailable / off" invert to not a PR whatever is stored; the freshness case and the
  new-key case read not a PR, then the rule after `invalidate(allExercisePRsProvider)`; the receipt's null /
  unavailable cases give no line; unseen twins and an unseen key give no line.
- `device_pr_rule_widget_readers_behavioral_test.dart`: the OFF run becomes a run with a stale stored
  `disable_device_pr_rule` (the rule still shows); no getter or a null getter gives no PR line.
- `device_pr_rule_coach_readers_behavioral_test.dart`: OFF cases deleted (rows, summary, exercise history, the cost
  test's OFF half); a stale stored switch is ignored; an unavailable rule sends no row `is_pr` and no summary keys;
  `snapshotPrFlagsOf` without `enabled`; no `isPr` gives no key; a summary throw gives null.
- `device_pr_rule_freshness_writers_behavioral_test.dart`: flags built before FINISH, the read at the tap gives the
  rule's answer for the new row (25-F9).
- `device_pr_rule_caller_wiring_test.dart`: the receipt's stored reads go to 0.
- `closeout_snapshot_keys_test.dart`: the OFF count case becomes "a stored switch is ignored: the rule counts both
  first logs".
- `snapshot_cardio_fields_test.dart`: the pure calls pass `isPr: false`; a new case pins no key without `isPr`.
- `today_workout_reads_logged_contract_test.dart`: Concentration Curl is stored false; the rule still flags it.
- `exlog_push_pr_flag_behavioral_test.dart`: test 12 becomes "a stored switch is ignored: the rule is pushed and the
  restore owes a follow-up"; new 12d (a pass that skips for a live restore still prunes a deleted row's
  fingerprint); 12c (the kill-switch iteration) removed; 24c repointed to the yield's presence.
- `streak_guardian_eligibility_test.dart`: a comment repointed.
- Audited unchanged: every other test file under `test/` naming a changed symbol or key (run, list in the build log).

## Mutation proof (rule 21)
16 mutants, each applied once (count checked before the write), run against the files that cover it, restored from
a copy and checked by sha256 (`b3iia_mutate.py`). The runner calls a mutant red only on a failing test, never on a
file that did not compile.

| Mutant | Result |
|---|---|
| A1 `isPrOf` falls back to the stored flag | red (6) |
| A2 the provider honours a stored `disable_device_pr_rule` | red (6) |
| B1 the receipt prints a stored-flag line for an undecided row | red (5) |
| B2 the receipt's per-name dedup dropped | survived: equivalent (the rule flags one row per name key and day, a receipt is one day, so two flagged rows of one name never meet) |
| C1 a row's `is_pr` falls back to the stored flag | red (3) |
| C2 an unavailable rule's rows claim `false` | red (1) |
| C3 an unavailable summary is empty instead of omitted | red (2) |
| C4 `pr_timeline_summary` emitted when null | red (1) |
| C5 a rule-read throw gives a rule with no flags | red (2) |
| C6 a summary throw gives an empty summary | red (1) |
| D1 the push sends the stored flag | red (20) |
| D2 the skip-for-restore path returns before the index commit (24-F2) | red (1, test 12d) |
| D3 the restore fingerprint reads the Hive row with its copy of the cloud flag gone (the b3-ii-b state, 26-F1) | red (3) |
| F1 the ban's allowlist matched by substring | red (1) |
| F2 the ban's comment stripping removed | red (1) |
| F3 the ban's pattern without the closing quote (matches `is_pro`) | red (2) |

15 of 16 red; the survivor is equivalent, with its reason. Analyze-only: a nullable `t` restored in the push loop is
caught by `flutter analyze` (null-aware warnings), not by a test.
