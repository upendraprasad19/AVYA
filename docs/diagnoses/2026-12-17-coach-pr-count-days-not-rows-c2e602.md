---
bug_id: c2e602
date: 2026-12-17
batch: coach-one-rule-b2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's getProgressSummary said pr_count 1 for a period in which the user set a PR on two exercises on the same day.
  Every PR count the app shows (the coach snapshot's total_prs, the receipt, the PR list) counts one PR per exercise per day,
  so the app said 2.
concept: Rule 25 (coach and app use one rule), OI-602. The tool counted DAYS that hold a flagged row.
sot_registry_entry: exercise_personal_records
writers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "_syncExerciseLogs stamps workout_log_exercises.is_pr from the app's PR rule (prFlagsOf; unchanged)", line: 616 }
  - { file: supabase/functions/_shared/pr_count.ts, method: "countPrRows, the new port: distinct (name key, day) among flagged rows", line: 22 }
readers:
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method_or_widget: "handler: pr_count = countPrRows(prRows) (was prDays.size)", line: 415 }
  - { file: lib/features/train/services/exercise_pr_flags.dart, method_or_widget: "prFlagDetailsOf / prFlagsOf, the app's one PR rule (one flagged row per name per day)", line: 141 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_rulePrTimelineSummary total_prs = the rule's isPr count (all history)", line: 1858 }
hive_key_prefix: exlog_
hive_key_formula: "WorkoutWriteService.exlogKey(date, name); unchanged."
sync_methods: [none]
restore_methods: [none]
cloud_table: workout_log_exercises
cloud_columns: [is_pr, exercise_name, exercise_id, workout_log_id]
contract_test_path: test/contracts/server_pr_count_parity_test.dart
related_bugs: [4e1a7c, b3e1a7, c1e616]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule). Known-good fix: a _shared/ port the surface imports, one fixture both sides' tests read.
ist_handling: unchanged: the row's day is resolveDay (the restore's rule), the window the tool's IST dates.
cross_account_guard: not_applicable (the tool reads the caller's rows by user_id; pure port).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The count is taken over the SAME deduped, in-window list as before (liveSummaryRows + inWindow): no second PR query. A
  nameless row keys on its exercise_id, so two nameless PR rows of one day do not collapse. The existing pr_count assertions
  (getProgressSummary_test.ts stale-PR and failed-set-read cases) are unchanged and green.
proposed_fix: >
  _shared/pr_count.ts countPrRows: the number of distinct (prNameKey, resolved day) pairs among rows with is_pr === true. It
  equals the number of flagged rows whenever the cloud holds one flagged row per name and day (what the app's rule produces) and
  stays the app's number if it ever holds two (plan review #1 could not rule out a missing-date-bucket row). The period is the
  tool's; the app's own total is over all history: same unit, said in the field comment. Registry row pinned; a flag pushed by an
  app build older than the one-rule push is an own: row (the server counts the flag the app pushed).
regression_test_planned: >
  supabase/functions/_shared/testdata/pr_count_fixture.json read by supabase/functions/_shared/pr_count_test.ts (the port) and
  test/contracts/server_pr_count_parity_test.dart (the fixture's flags and count are prFlagDetailsOf's and prFlagsOf's own
  answers); a tool test (two exercises, one day = 2). The cloud flag being the rule's answer is the existing
  test/contracts/exlog_push_pr_flag_behavioral_test.dart. MUTATION PROOF (self-attested, applied once, match count 1,
  restored): countPrRows keyed on the day alone (the old count): 3 Deno tests red (the fixture's two-names case, the hand case,
  the tool test).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code change; the Dart test runs the app's rule over the fixture rows." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 12:43 IST from the merge commit 93bb4a4ed (PR #546): ai-proxy v141; the live files equal the merge commit file for file (decoded multipart body) and the function answers its own 401 to an anon bearer. Rollback point: the previous live version, found equal to main before the merge." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron reads this tool." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives the app rule and the port; the push that writes is_pr is pinned by exlog_push_pr_flag_behavioral_test." }
impact_analysis: >
  The coach's PR count for a period rises when two or more exercises hit a PR on one day; never falls. No app change.
---

# Coach PR count: one per exercise per day, as the app counts

See the front matter.

## B-pass (review docs/reviews/a41a62b2b-review.md)

B-pass F2: the row construction in the tool was unpinned (id-before-name and `is_pr !== false` survived). A tool test now covers two ids of one exercise name on one day (1 PR) and a null flag; both mutants red.
