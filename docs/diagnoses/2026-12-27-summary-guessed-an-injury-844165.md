---
bug_id: 844165
date: 2026-12-27
batch: summary-no-guess (OI-764)
tier: l_fix
status: fixed_in_code_deploy_pending
blast_radius: catastrophic
symptom: >
  The nightly chat summary wrote "Health: knee pain (Nov 2026)" for a user who has none. Seen live on 2026-12-27 on rolling-context v36, one of 12 summaries of
  throwaway accounts. The earlier summary held "Noted: clarification regarding their knee" and "Coach: keep squats above parallel", and no injury.
concept: What the nightly summary makes of a note about a fact taken back, OI-764.
sot_registry_entry: coach_chat_archive
writers:
  - { file: supabase/functions/rolling-context/summary_carry.ts, method: "TAKEN_BACK", line: 55 }
readers:
  - { file: supabase/functions/rolling-context/index.ts, method_or_widget: "buildSummaryRequest", line: 133 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: user_daily_snapshots
cloud_columns: [snapshot_json]
contract_test_path: supabase/functions/rolling-context/archive_user_test.ts
related_bugs: [e27b64, b2a7e4, c747a1]
recurrence: >
  Second fault of the same line. e27b64 told the model to drop such a note; it did, and then filled the health line from what the note and the advice hinted at,
  because every health fact of the earlier summary "stays": our reading, not measured (plan, section 2).
ist_handling: "not touched: the dates in the prompt are IST as before."
cross_account_guard: "not touched: one user's chat, one user's summary."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No code cuts the note out before the model sees it: the wordings are free, and a word list would take a true injury with it.
proposed_fix: >
  The words that told the model to drop such a note of the earlier summary are gone again. Nothing is added.
regression_test_planned: >
  archive_user_test.ts (the line, the whole request), summary_model_test.ts: the live answer is a wrong answer of trace_before, and three new cases
  (38 for the real model).
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code changes." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none involved." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed by hand; a stored summary is written from the one before when its user has 50 messages again, so an invented line would stay: plan, section 4, other accounts." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "in the code; live with the next deploy of rolling-context, which needs the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the job and its time stay." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "12 summaries of the live model read on 2026-12-27: one holds the invented injury. The version before was put back the same morning (v37, code of v35). Whether the model obeys the new words is not known until the runs of the plan's section 4." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the summary is a text as before." }
impact_analysis: >
  Users with 50 chat messages or more. No user but test accounts exists before the store launch.
---

# The summary that guessed an injury

See the front matter and `docs/plans/summary-no-guess.md`.

## Breaks

On a copy, over the four test files of `rolling-context` (52 tests, green without a break).

| Broken | Tests red |
|---|---|
| the words are back | 3 |
| the whole line left out | 2 |
| "Keep a fact the user corrected" gone | 2 |

They hold the words, not the model: that is what the live check is for.

## Afterwards

The fault came again on v38, live on 2026-12-27: the words taken out here were not its cause. See `7b41d9`.
