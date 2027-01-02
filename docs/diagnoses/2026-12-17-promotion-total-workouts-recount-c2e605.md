---
bug_id: c2e605
date: 2026-12-17
batch: coach-one-rule-b2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The nightly promotion job wrote trigger_metadata.total_workouts and the ceremony's "you've completed N sessions" from a
  recount of distinct workout_logs dates, while the app's rank state, Profile and the coach's getPromotionStatus state the
  stored total_workouts_done. The two can differ, so the promotion message could name a different count from the screen.
concept: Rule 25, OI-605. A second derivation of a number the app states; no rank gate reads it.
sot_registry_entry: server_rank_rules
writers:
  - { file: supabase/functions/evaluate-rank-promotions/index.ts, method: "handler: totalWorkouts = storedTotalWorkouts(progressRow?.total_workouts_done) (was countDistinctDates over a per-user workout_logs read)", line: 345 }
  - { file: supabase/functions/_shared/rank_engine.ts, method: "storedTotalWorkouts, the new port of RankService.totalWorkoutsDone", line: 126 }
readers:
  - { file: lib/core/services/rank_service.dart, method_or_widget: "RankService.totalWorkoutsDone, the app's read of progress.total_workouts_done", line: 365 }
  - { file: supabase/functions/_shared/tools/progress/getPromotionStatus.ts, method_or_widget: "total_workouts (now through storedTotalWorkouts; same result as its finiteInt)", line: 209 }
  - { file: supabase/functions/_shared/ceremony_text.ts, method_or_widget: "the ceremony text prints the count it is given", line: 101 }
hive_key_prefix: progress
hive_key_formula: "userBox['progress']['total_workouts_done']; unchanged."
sync_methods: [none]
restore_methods: [none]
cloud_table: user_progress
cloud_columns: [total_workouts_done]
contract_test_path: test/contracts/server_stored_total_workouts_parity_test.dart
related_bugs: [f9bf1c, 3a7b9f, 0ebfcb, 4b2a7c]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule). Known-good fix: a _shared/ port the surface imports, one fixture both sides' tests read. Earlier work on this number: f9bf1c moved the server from row counts to distinct days (closer to the app, still a
  recount); 0ebfcb made the app's stored count the one after-completion bookkeeping writes.
ist_handling: not_applicable (no date logic; the removed read had none).
cross_account_guard: not_applicable (service-role cron, per user row).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  Value-semantics sweep (root CLAUDE.md 4.1.5 point 3): grep of total_workouts over supabase/functions, lib and test. Readers
  of trigger_metadata.total_workouts: none (the app's own promotion write at rank_service.dart:122 writes the stored count; no
  function, migration or screen reads the metadata). The ceremony text prints N only. Gates: rank_engine.ts:83 and
  rank_gates.ts:44 would read the count if a gate set totalWorkoutsAtLeast; none does (a new test pins that). Failure shape:
  the removed read skipped ONE user on its own error; the count now comes from the batch user_progress pre-fetch, which
  already fails the whole run for the columns it reads, so one per-user failure mode is removed and none is added. The SoT
  concept completed_day_count_server lost this reader and its constraint 1 was amended; CRON_REGISTRY row 040 rewritten.
proposed_fix: >
  storedTotalWorkouts(v): a finite number truncated toward zero (never -0), anything else 0, as the app's num.toInt() with its
  catch. The job adds total_workouts_done to the batch user_progress select and drops the paged workout_logs read with its two
  imports. A user with no progress row states 0, as the app shows. Old vs new number: the weekly recalc keeps the stored count
  at or above the distinct-day count (mergeMonotonicTotal), so the stated number is the same or higher than before, and equal
  to the screen's.
regression_test_planned: >
  supabase/functions/_shared/testdata/stored_total_workouts_fixture.json read by
  supabase/functions/_shared/stored_total_workouts_test.ts and test/contracts/server_stored_total_workouts_parity_test.dart
  (RankService.totalWorkoutsDone over a seeded Hive box). evaluate-rank-promotions/index_test.ts: the stored count on the row
  and in the ceremony when the log dates say otherwise; 0 with no stored count and truncation; no workout_logs read at all.
  These REPLACE the four tests of the removed read (M24 distinct total, the NULL-date row, M35 one user's read throwing, M56a
  a truncated read): there is no per-user read left to fail. MUTATION PROOF (self-attested, applied once, match count 1 each,
  restored): Math.trunc -> Math.round and the job reading another column: 3 Deno tests red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code change; the Dart test runs RankService.totalWorkoutsDone over the fixture (9 cases)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the Dart test seeds userBox progress and reads it through the app's reader." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 12:43 IST from the merge commit 93bb4a4ed (PR #546): evaluate-rank-promotions v35 and ai-proxy v141; the live files equal the merge commit file for file (decoded multipart body) and the function answers its own 401 to an anon bearer. Rollback point: the previous live version, found equal to main before the merge." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "the 00:00 IST job is unchanged in schedule and auth; it issues up to 20 fewer page reads per user. First run after the deploy is read in cron_call_log." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives the app reader and the port; the job test states the stored count on the row and in the ceremony." }
impact_analysis: >
  The promotion row and message name the count the app shows. A user with no user_progress row is told 0 sessions (the app
  shows 0 too). The job reads less.
---

# Promotion job: the stored workout count, not a recount

See the front matter.

## B-pass (review docs/reviews/a41a62b2b-review.md)

B-pass F1 and F4: the job's test fake ignores column lists, so a select without total_workouts_done passed every test and would have stated 0 for everyone; the test now asserts every user_progress read selects the column (mutant red). storedTotalWorkouts sits above the isFloorRank comment, not inside it.
