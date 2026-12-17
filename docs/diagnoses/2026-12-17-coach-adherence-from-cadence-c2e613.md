---
bug_id: c2e613
date: 2026-12-17
batch: coach-one-rule-b2
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The captain manual told the coach to see "adherence dropping" in snapshot.cadence + workout_logs_count. cadence is workouts
  LOGGED per week over 28 device-clock days against a plan_target that defaulted to an invented 4, so a 3-day plan fully done
  read as 75 percent and extra sessions on rest days read as over 100. The app's adherence is the completion rule (planned
  training days completed).
concept: Rule 25, OI-613 (the carried obligation L3B-CADENCE). The coach inferred a number the app computes by another rule.
sot_registry_entry: ai_snapshot_building
writers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext: workout_adherence_4w = getWorkoutAdherence(days: 28); cadence.plan_target = the stored days_per_week or null", line: 295 }
  - { file: supabase/functions/_shared/captain_manual.ts, method: "PARITY_MANUAL_NEW.adherenceSignal and inferFrom (old texts in PARITY_MANUAL_OLD)", line: 233 }
readers:
  - { file: supabase/functions/_shared/captain_manual.ts, method_or_widget: "captainManual(): the WHY-NOW signal list reads the adherence key", line: 304 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "getWorkoutAdherence, the app's one adherence rule", line: 1150 }
  - { file: supabase/functions/_shared/adherence.ts, method_or_widget: "workoutAdherence, the server port behind getProgressSummary.adherence_pct (unchanged)", line: 1 }
hive_key_prefix: schedule_
hive_key_formula: "'schedule_' + istDateStr(date), read by the existing adherence walk; nothing new is written."
sync_methods: [none]
restore_methods: [none]
cloud_table: daily_snapshots
cloud_columns: [snapshot]
contract_test_path: test/contracts/coach_snapshot_adherence_behavioral_test.dart
related_bugs: [4e2b7d, 5b8e3d, c7d4e2]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule). Known-good fix: a _shared/ port the surface imports, one fixture both sides' tests read. Coach prose cannot be pinned; the row is test: on the manual's text.
ist_handling: the adherence walk is the app's own (IST days, today only once completed); unchanged. cadence keeps its device-clock 28 days and is now named a raw count.
cross_account_guard: not_applicable (the builder reads the signed-in user's boxes through the repository).
provider_invalidations: none (the snapshot is built per turn).
telemetry_op_types: none.
forbidden_patterns_checked: >
  The new key is in trimKeepKeys unconditionally: a non-kept map is halved to its first keys, which would drop rate_percent.
  It is built in a try/catch and omitted on a throw (the server's key-by-key merge keeps the day's last good one). Why not the
  existing workout_adherence key: it is sent only on a question that contains progress / how am i / improvement /
  transformation / results, over 90 days; the why-now signal needs a recent figure on every turn. Manual text constraints
  met: it matches exactly once per served variant; it never contains "snapshot.cadence." with a dot; inferFrom stays one noun
  list. Frozen goldens (parity_texts_pre_3d_iii.json, captain_prompt_chat_pre_3d_v.json) were NOT regenerated and pass, which
  proves the switch restores the old bytes; only parity_texts_on_3d_iii.json was re-captured and its diff read (the new key,
  one word in inferFrom). Snapshot size: the key adds about 82 characters ({"planned":12,"completed":9,"missed":3,
  "rate_percent":75} plus its name) to the kept set (limit 7,500; the size tests are green).
proposed_fix: >
  App: workout_adherence_4w on every snapshot (the app's own rule, 28 days); plan_target null when the profile holds no
  days_per_week. Server: the manual reads adherence from that key, else the 90-day key, else getProgressSummary.adherence_pct
  (the pinned server port, which also covers app builds that predate the key), and never from the cadence or the log count.
  Behind the existing switch DISABLE_COACH_PARITY_TEXT_RULES. The snapshot contract and the key manifest list the new key.
regression_test_planned: >
  test/contracts/coach_snapshot_adherence_behavioral_test.dart (the key equals getWorkoutAdherence(days: 28) on data where the
  7-, 28- and 90-day answers differ; no rate with nothing planned; never trimmed; plan_target null) and
  supabase/functions/_shared/captain_manual_adherence_test.ts (the new line once, the old never, the order of trust, the
  switch restores the old line). test/ai_coach/snapshot_keys_test.dart "plan_target defaults to 4" was rewritten to expect
  null. MUTATION PROOF (self-attested, applied once, match count 1 each, restored): the window 28 -> 90 and the key removed
  from trimKeepKeys: 2 Dart tests red; the old literal restored in the manual: 3 Deno tests red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the snapshot key and plan_target; 1,271 tests of the coach, profile, rank and snapshot folders green; flutter analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the key reads the existing schedule rows through getWorkoutAdherence; nothing is written." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "deployed 2026-12-17 12:43 IST from the merge commit 93bb4a4ed (PR #546): ai-proxy v141 and weekly-report v57; the live files equal the merge commit file for file (decoded multipart body) and the function answers its own 401 to an anon bearer. Rollback point: the previous live version, found equal to main before the merge." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job changes; weekly-report bundles the manual but has no snapshot." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "test/contracts/server_text_snapshot_paths_test.dart resolves snapshot.workout_adherence_4w and snapshot.workout_adherence against a snapshot built by the app's writers." }
impact_analysis: >
  The coach's adherence talk matches the app's count. Until the next app build the manual's fallback (the tool) covers the
  missing key. The snapshot grows by about 82 characters.
---

# Coach adherence: the app's own count, never the cadence

See the front matter.

## B-pass (review docs/reviews/a41a62b2b-review.md)

B-pass F6: a throwing adherence read omits the key (test seam debugWorkoutAdherence4w; the empty-map mutant red). plan_target reads an int, as the plan summary's own cast does. Cost measured: getWorkoutAdherence(days: 28) takes 4.1 ms per call on a 4,380-key workout box (two years of schedule, workout and exercise rows) on the build machine; it runs once per snapshot build.
