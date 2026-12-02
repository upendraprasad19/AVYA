---
bug_id: 65d0a1
date: 2026-12-02
batch: coach-parity-l4d-i
status: fixed
blast_radius: catastrophic
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The server's "plateau" was not
  the app's plateau. compute_coach_signals_for_user scored plateau_risk_score from a 10-day flat body weight plus
  10-day calories over target (1.0 both, 0.5 one); plateau-alert pushed every PRO user at >= 0.7 and the coach prompt
  carried "Risk: plateau_risk=..." at >= 0.5. The app's one plateau definition (founder ruling (g), 2026-11-30) is the
  e1RM scan over compound lifts (plateau_scan.dart). Live 2026-12-02: 42 of 50 coach_memory rows held a score. The
  same function's day windows were UTC dates ((now() - interval 'N days')::date) and days_no_weigh was a fractional
  difference from UTC midnight (P4).
concept: >
  A second derivation of what the app already decides (the initiative's class): a server score named "plateau" built
  from inputs the app's plateau never reads. Landing 4d-i removes it (NULL) so nothing reads a wrong plateau; 4d-ii
  ports the app's scan, 4d-iii rebuilds the push on it.
sot_registry_entry: >
  No new concept: the score has no reader after this change (coach prompt line removed; plateau-alert selects nobody).
  The server port of the app's plateau scan is registered in 4d-ii.
writers:
  - { file: test/sql/coach_signals_no_plateau_draft.sql, method: "compute_coach_signals_for_user — plateau column NULL on both returns, IST windows; the score reset UPDATE", line: 27 }
  - { file: supabase/functions/compute-coach-signals/index.ts, method: "computeSignalsForUser — upserts the RPC's three values into coach_memory (unchanged; now writes NULL)", line: 121 }
readers:
  - { file: supabase/functions/_shared/coach_memory.ts, method: "renderCoachMemoryBlock — the plateau line removed", line: 102 }
  - { file: supabase/functions/plateau-alert/index.ts, method: "handler — .gte(plateau_risk_score, 0.7) now matches nobody (NULL)", line: 103 }
  - { file: supabase/functions/re-engagement/index.ts, method: "reads dropout_risk_score only (its IST windows shift the inputs)", line: 145 }
  - { file: lib/features/ai_coach/models/coach_memory.dart, method: "CoachMemory.fromJson — model only, no logic reads it", line: 121 }
hive_key_prefix: none
hive_key_formula: "None. A server-only score."
sync_methods: none changed.
restore_methods: none changed.
cloud_table: coach_memory (plateau_risk_score set NULL), and the function's inputs read unchanged (workout_logs, ai_coach_interactions, weight_logs, sleep_logs, subscriptions, user_progress, users).
cloud_columns: none changed (the column stays; its value is NULL).
contract_test_path: test/contracts/coach_signals_no_plateau_migration_test.dart
related_bugs: [4c7e1a, 85e99f]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30),
  not a recurrence of a fixed bug. Nearest priors: 4c7e1a (4c: server nutrition and completion rules moved onto the
  app's) and 85e99f (4a: the evening pushes moved onto the strip rule). Known-good fix: one rule; a server value that
  cannot equal the app's is removed rather than kept beside it.
ist_handling: >
  v_today = (now() at time zone 'Asia/Kolkata')::date; the two workout windows and the sleep window are `v_today - N`
  (dates); days_no_weigh = v_today - max(weight_logs.date) in whole IST days. The 7-day message count stays an instant
  window (created_at is a timestamp).
cross_account_guard: >
  SECURITY DEFINER, SET search_path TO 'public' and EXECUTE for service_role only are restated (CREATE OR REPLACE
  resets the security mode and proconfig otherwise; supabase/migrations/CLAUDE.md); a self-check DO block aborts the
  migration when any of them, the output columns or the missing-user return changed, or a stored score is left.
provider_invalidations: none (server only).
telemetry_op_types: none new.
forbidden_patterns_checked: >
  count(id) on ai_coach_interactions (scripts/check_usage_counter_source.dart passes with no allowlist entry). No user
  id or score in the repo (public): the old scores are not exported; only a count (42 of 50) is recorded. No new Gemini
  call.
proposed_fix: >
  Migration 197 (reviewed as the draft test/sql/coach_signals_no_plateau_draft.sql): compute_coach_signals_for_user
  rewritten from its live body with the plateau block and its nine variables deleted, NULL for the plateau column on
  both returns, IST day windows, count(id); the grants restated; every stored plateau_risk_score set NULL; a
  self-check. The coach prompt's plateau line removed (`_shared/coach_memory.ts`); stale comments in plateau-alert and
  compute-coach-signals and docs/architecture/ai.md updated.
regression_test_planned: >
  supabase/functions/_shared/coach_memory_render_test.ts (behavioral: no plateau text at 0.9, the dropout line kept,
  the renderer source never reads the field); test/contracts/coach_signals_no_plateau_migration_test.dart (presence);
  the local SQL rehearsal test/sql/coach_signals_no_plateau_local.sh (cases against the old live body + mutants).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app logic reads plateau_risk_score (CoachMemory model only, coach_memory.dart:60,93,131); git grep over lib/ and test/." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The app mirrors the whole coach_memory row into Hive (daily-snapshot/index.ts:820-828 -> sync_service.dart:1367-1368) and the AI snapshot sends mem.toJson() (ai_snapshot_builder.dart:985-988; coach_memory.dart:93 includes a non-null score): a stale score reaches the coach as snapshot data until the next mirror carries the NULL row (self-heals). No app logic reads it." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "compute_coach_signals_for_user replaced (migration 197); no table or column change; live_schema_columns.json unchanged." }
  - { tier: 4, name: postgres_data, status: fixed_in_this_batch, evidence: "coach_memory.plateau_risk_score set NULL (42 of 50 rows held a score, read-only count 2026-12-02); dropout and upgrade columns untouched (rehearsal C9)." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 197 applied after review with its ledger entry; the draft is deleted in the same commit." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "The 13 bundles that include _shared/coach_memory.ts are redeployed from main after the merge (section Deploy record)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "compute-coach-signals nightly (02:30 IST) and proactive_plateau_alert (19:00 IST) unchanged; the first writes NULL, the second selects nobody. Live search 2026-12-02: no other function, view or materialized view reads plateau_risk." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "No policy touched; the function stays service_role only (self-check + rehearsal C10)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: plateau-alert stops pushing (it selects nobody) until 4d-iii; no other push changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The coach prompt (ai-proxy -> renderCoachMemoryBlock) no longer names a plateau; the app's insight (plateau_scan.dart) is unchanged." }
impact_analysis: >
  Catastrophic tier by the SECURITY DEFINER function. Effects: no plateau push and no plateau prompt line until 4d-iii
  (quieter, never louder: D-1); the dropout score's day windows move from UTC to IST dates and days_no_weigh becomes
  whole days (at the 02:30 IST cron the change is under 0.002; re-engagement reads it with no threshold change); on
  apply day the reset bumps updated_at of the rows that held a score (the nightly compute already bumps every active
  user's row, so only users outside active_users_for_signals see an extra bump).
---

# Coach signals: the old plateau score goes (OI-538 Landing 4d-i)

## What was wrong
`compute_coach_signals_for_user` (live body = migration 028 without comments) called a user "on a plateau" when their
body weight moved less than 0.3 kg over 10 days and they ate more than 100 kcal over target on average. That is not
the app's plateau: the app's coach insight flags a compound lift whose estimated 1RM has stayed within 5 % over at
least 28 days and three sessions (`plateau_scan.dart`). Two server readers acted on the wrong score: `plateau-alert`
(PRO push at >= 0.7) and the coach prompt (`Risk: plateau_risk=...` at >= 0.5). The same function took its day
windows as UTC dates.

## The fix
- Migration 197 (draft `test/sql/coach_signals_no_plateau_draft.sql`): the plateau block and its nine variables are
  gone; the function returns `NULL::real` for `plateau_risk_score` on both returns (the shape is kept, so
  `compute-coach-signals` and the app's model are untouched); the windows are IST dates; `count(id)`; grants restated;
  `UPDATE coach_memory SET plateau_risk_score = NULL WHERE plateau_risk_score IS NOT NULL`; a self-check.
- `_shared/coach_memory.ts`: the plateau line removed from `renderCoachMemoryBlock`.
- The old live body is kept as `test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql` (the rehearsal's old
  function and the rollback).

## Stated divergences and residuals
- No plateau push until 4d-iii (D-1: quieter is acceptable).
- Cleared scores are not restorable from the repo (derived values; the repo is public, so they are not exported).

## Mutations (rule 21)
| Test | Mutation | Result |
|---|---|---|
| `_shared/coach_memory_render_test.ts` | plateau line restored in `renderCoachMemoryBlock` (marker count 1) | 3 of 3 red |
| `_shared/coach_memory_render_test.ts` | the dropout line's `lines.push` replaced by `void` (count 1) | red |
| `test/sql/coach_signals_no_plateau_local.sh` | 21 SQL mutants (plateau back, early return 0, no reset, reset every row, a UTC window, both history edges, today shifted, weigh-in days +1, each dropout weight, the 14-day default, each upgrade edge, the two-gate value, the paid value, INVOKER, no search_path) | 21 killed |
| equivalent, stated | each restated REVOKE (live ACL has no such entry; CREATE OR REPLACE keeps the ACL); `count(id)` vs `count(*)` (id NOT NULL) | pinned by source in `test/contracts/coach_signals_no_plateau_migration_test.dart` |
