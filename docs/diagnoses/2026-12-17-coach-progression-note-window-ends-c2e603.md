---
bug_id: c2e603
date: 2026-12-17
batch: coach-one-rule-b2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  getExerciseHistory and getPRTimeline ended with "Progression: 100 kg (date) to 90 kg (date), down." after a lighter last
  session in the asked window, while the app's PR trend sheet for the same exercise read "First log 1 Feb: 90 kg · now 120 kg":
  the record had risen.
concept: >
  Rule 25, OI-603. The note compared the first and the latest valued event of the asked WINDOW; the app's journey line runs
  over the full series and its "now" is the standing PR.
sot_registry_entry: server_pr_value
writers:
  - { file: supabase/functions/_shared/pr_journey.ts, method: "prJourneyNote / prDayLabel, the new port of prJourneyLine", line: 33 }
readers:
  - { file: supabase/functions/_shared/tools/progress/getPRTimeline.ts, method_or_widget: "handler: journey note (progressionNote deleted)", line: 110 }
  - { file: supabase/functions/_shared/tools/progress/getExerciseHistory.ts, method_or_widget: "handler: journey note, also in the empty-window answer", line: 96 }
  - { file: lib/features/home/widgets/pr_trend_sheet.dart, method_or_widget: "prJourneyLine, the app's line under the PR chart", line: 44 }
  - { file: lib/features/train/services/exercise_pr_series.dart, method_or_widget: "buildExercisePrSeries: the best value per day in the PR's unit", line: 180 }
hive_key_prefix: exlog_
hive_key_formula: "WorkoutWriteService.exlogKey(date, name); unchanged."
sync_methods: [none]
restore_methods: [none]
cloud_table: workout_log_exercises
cloud_columns: [exercise_id, exercise_name, logging_type, weight_kg, reps, duration_seconds, distance_km, workout_log_id]
contract_test_path: test/contracts/server_pr_journey_parity_test.dart
related_bugs: [4e1a7c, 592da4, c2e602]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule). Known-good fix: a _shared/ port the surface imports, one fixture both sides' tests read.
ist_handling: unchanged: each log's day is the restore's resolved day; the label is day and month (the app's prDayLabel).
cross_account_guard: not_applicable (the read is by user_id; pure port).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The line is built from values.logs (ALL history), filtered to the asked name key (the read matches by ilike on the id, so
  other name keys can be present), never from the windowed list. Both values print through the PR's logging type and unit
  (formatPrValue with pr.loggingType), never the first log's own. No note when values are unavailable. The old note
  "Only one PR on record ... Not enough data for trend analysis." would contradict a journey line and now reads "Only one PR
  on record".
proposed_fix: >
  _shared/pr_journey.ts prJourneyNote(logs, nameKey, pr): per day the greatest value in the PR's unit; fewer than two days or
  no PR gives null (the app shows "Log it again to see your trend", the tool adds no note); else
  "First log <d MMM>: <first day's best> · now <pr.text>". Both tools add it to notes, also when the asked window or range is
  empty (the app shows it whatever range is picked). progressionNote is deleted. Registry rows pinned for both tools.
regression_test_planned: >
  supabase/functions/_shared/testdata/pr_journey_fixture.json (cloud rows in the shape of pr_value_fixture.json) read by
  supabase/functions/_shared/pr_journey_test.ts and test/contracts/server_pr_journey_parity_test.dart (a real restore, then
  loadAllExercisePRs, buildExercisePrSeries, prJourneyLine). Tool tests: all history vs the window, an empty window, one PR on
  record. The two assertions of the old text were repointed. MUTATION PROOF (self-attested, each applied once, match count 1,
  restored): "now" = the last day's value: 5 Deno tests red; the windowed list passed to the port in getExerciseHistory: 2 red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code change; the Dart test runs the app's line over a real restore of the fixture rows (8 cases)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the Dart test restores the fixture's cloud rows into Hive and reads them through the app's own readers." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 12:43 IST from the merge commit 93bb4a4ed (PR #546): ai-proxy v141; the live files equal the merge commit file for file (decoded multipart body) and the function answers its own 401 to an anon bearer. Rollback point: the previous live version, found equal to main before the merge." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron reads these tools." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture: the app's line after a restore equals the port's line over the same cloud rows, in kg, reps, seconds (timed and cardio) and km." }
impact_analysis: >
  The coach states the same journey the app's PR sheet shows. A dip inside the asked window no longer reads as "down".
---

# Coach progression note: the app's journey line over all history

See the front matter.

## B-pass (review docs/reviews/a41a62b2b-review.md)

B-pass F3 and F5: a fixture case with a first day in another unit than the PR (app side by a real restore) and a port-level test for two logs on one day (a restore holds one per day and name, so the fixture cannot); both mutants red. In an empty window an exercise that has history is no longer told to check its spelling beside the journey line.
