---
bug_id: 6d2f9b
date: 2026-12-23
batch: restore-honest-result (scale and cost board item 1c)
status: fixed
blast_radius: platform
related_bugs: [b4e7a1, b7e4c1]
recurrence: "Same class as b4e7a1 (streak_decay_restore_settled_marker): a restore that swallows each step's failure is read as complete by its caller. That fix built the failure collector for ONE reader, the streak marker; the result, the log line and the screen kept saying success. b7e4c1 gave each step its 45 s ceiling and so made a timed-out step end quietly. This fix gives the collector's answer to every reader."
symptom: |
  Founder, web, 2026-12-22: Home showed an old saved copy (Monday missed, streak 0, old calorie target) while the server had Monday done, and nothing said so. client_errors: about 25 restore_* TimeoutException rows at 11:41 to 11:46 UTC, then restore_completed status=success total_ms=581597 path=legacy_fallback at 11:49:49 UTC. Live, 30 days to 2026-12-22: 158 restores logged success, 22 of them (9 accounts) with a failed streak-critical op.
concept: restore_health
sot_registry_entry: restore_health
writers:
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_safeRestoreOp: catches every step's error and timeout and completes normally", line: 3276 }
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_finishRestore (new): the end of both paths, which logged status=success and returned RestoreResult.success() whatever had failed", line: 2593 }
  - { file: lib/core/services/restore_health.dart, method_or_widget: "RestoreHealth.end (new): the one writer of the issue and of restore_last_ok_at", line: 133 }
readers:
  - { file: lib/core/services/sync_service.dart, method_or_widget: "restoreFromCloudForUser: title heal, goal heal, proposal decisions, settled marker", line: 2310 }
  - { file: lib/features/auth/screens/restoring_screen.dart, method_or_widget: "background restore: runs the heal", line: 337 }
  - { file: lib/features/home/widgets/restore_issue_banner.dart, method_or_widget: "RestoreIssueBanner (new)", line: 16 }
hive_key_prefix: "restore_last_ok_at"
hive_key_formula: "userBox['restore_last_ok_at'], UTC ISO-8601, one per account's box"
sync_methods: []
restore_methods: [restoreFromCloudForUser]
cloud_table: none
cloud_columns: []
contract_test_path: test/sync/restore_honest_result_test.dart
ist_handling: ["RestoreCopy.when shows the stored UTC time as IST through istDateOf / istDateStr"]
provider_invalidations: []
telemetry_op_types:
  success: [restore_completed, restore_retry]
  failure: [restore_completed]
cross_account_guard: "RestoreHealth.end counts only when no account change ended the run and its uid is both the live user and the open Hive owner; the banner compares the issue's uid with the open owner."
forbidden_patterns_checked:
  - { pattern: "a full-restore exit that returns RestoreResult.success() without asking RestoreFailureCollector.current", absent: true, scope: "lib/core/services/sync_service.dart" }
proposed_fix: |
  Both exits go through _finishRestore: a failed op of kStreakCriticalRestoreOpTypes gives RestoreResult.partial with the op names and logs status=partial .. failed=<ops>. The wrapper's guards need a true success; the background heal runs after a partial restore as before, so rows that did arrive show up. RestoreHealth keeps the issue; Home shows a banner with the time of the last complete reload and Retry; the app retries on resume with growing gaps, one probe request first, never beside a running restore, never in a workout. Switches disable_restore_honest_result and disable_restore_auto_retry. How ops merge data is unchanged.
regression_test_planned: |
  test/sync/restore_honest_result_test.dart (the real restore against the stub server, both paths), test/sync/restore_health_test.dart (simulated clock), test/widgets/restore_issue_banner_test.dart. Changed: streak_reckon_restore_settled_behavioral_test (b, b-*), restore_legacy_single_plan_fetch_test (two cases) and telemetry_event_kinds_test asserted or allowed the old result.
mutation_proof: |
  Rule 21: 24 mutants, each applied (the script refuses one whose text is absent) and restored; every one reddened 1 to 5 tests. Among them: partial returned as success (5 red), the switch ignored, end not reported, the launch run dropped when the boxes open, an old account's run reporting after A-B-A, the live user or the open owner not checked, no latch, a start beside a running restore, no second check after the probe, no probe, no gap, a gap that never grows or never resets, a retry in a workout, no heal after a partial restore, another account's banner. After the code review 15 more (each reddened at least one test) for the rules it changed or found untested. No automated test waits out the real 45 s ceiling: a timed-out step takes the same catch as a failed one, and the browser check held the reads for it.
impact_analysis: |
  About one restore in seven now returns partial: the title heal, goal heal and proposal decisions wait for the next complete restore (all repeatable), the streak marker rule is unchanged. restore_completed rows with status=partial count as errors. A step that is not in the critical set (nutrition logs, weight, water) does not make a restore partial, by the founder's definition. A retry is at most one full restore per gap.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "sync_service.dart, restore_health.dart, restore_issue_banner.dart, app.dart; new and related tests green; flutter analyze without warnings." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Real-Hive tests: restore_last_ok_at written only on a complete restore and read back; both switches read from configBox." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: verified, evidence: "Read-only query of client_errors on 2026-12-22: 22 of 158 restores that logged success had a failed critical op." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "Web build against a local stub server: critical reads answered 500 at launch: banner on Home. Server down: Retry sent ONE request and said so. Reads held 60 s: four steps hit the 45 s ceiling, logged status=partial total_ms=90112 with their names. Healthy again, page clock +15 min, six simulated visibilitychange returns: one restore, status=success, banner gone. Not seen: a real hidden tab (the test browser sends no such event) and a phone." }
---

# A failed restore was reported as a success

Every step of the full restore swallows its own failure, and both ends of the restore then said "success". Home showed the saved copy with no word about it.
The failed steps were already collected, but only the streak marker read them. Now the result, the log, Home and the retry read them too.
