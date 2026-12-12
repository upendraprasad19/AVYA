---
bug_id: 4e2a6c
date: 2026-12-03
batch: coach-parity-l4e-ii-a2-i
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. Weight change had three rules.
  The app (Nutrition History's monthly rows) states the last weigh-in in the period minus the last weigh-in before it
  (any age), else first to last inside, one decimal, "0.0 kg", a dash for none. The coach's getProgressSummary gave
  last minus first INSIDE the period only, two decimals (so a user who weighed once this month and once last month
  had no change for the coach and one in the app). The weekly report read the newest 14 weigh-ins of any age (no
  date bound), printed newest minus oldest of those as "over N entries" (so its "week" could span months), dropped
  the read's error and printed "N/A" on a failed read as on an empty one.
concept: >
  A second derivation of what the app already decides (the initiative's class). One rule, written once per language:
  lib/core/utils/weight_change.dart (weighIns, weightChangeOver, weightChangeText; weightFor now calls it) and
  _shared/weight_change.ts (a port), held equal by one fixture both sides run. getProgressSummary and the weekly
  report compute through the port, with one extra read: the last weigh-in before the period.
sot_registry_entry: >
  weight_change_rule (new concept): writer HealthWriteService.logWeight (weight_<istDate>, pushed to weight_logs);
  readers nutrition_history_views.dart weightFor, getProgressSummary, weekly-report weight_block.ts;
  behavioral_test_path test/contracts/weight_change_rule_parity_test.dart.
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logWeight — weight_<istDate>, one per IST day", line: 165 }
readers:
  - { file: lib/features/nutrition/services/nutrition_history_views.dart, method: "weightFor — weightChangeOver keyLength 7", line: 406 }
  - { file: lib/core/utils/weight_change.dart, method: "weightChangeOver — the device rule", line: 49 }
  - { file: supabase/functions/_shared/weight_change.ts, method: "weightChangeOver — the server port", line: 43 }
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method: "handler — weightAnchor read and the change", line: 188 }
  - { file: supabase/functions/weekly-report/index.ts, method: "readWeekWeights / weeklyWeightLine call sites", line: 307 }
hive_key_prefix: weight_ (read only; no key or value change).
hive_key_formula: unchanged.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: weight_logs (read only).
cloud_columns: none changed (date, weight_kg read).
contract_test_path: test/contracts/weight_change_rule_parity_test.dart
related_bugs: [c7d4e2, a9c3e2, 4e2a5c]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30),
  not a recurrence of a fixed bug. c7d4e2 (Landing 3b) moved the snapshot's latest weight onto weightEntriesOf;
  a9c3e2 is the snapshot size bound that covers weight_trend (its move is 4e-ii-a2-ii). Known-good fix (4e2a5c, 4e1a7c): one rule,
  one fixture both sides run, every reader through it.
ist_handling: >
  The period is IST day keys (getProgressSummary's sinceDate..today, the report's istDatesEnding(7)); weight_logs.date
  is the IST day the app wrote. The anchor read is .lt("date", from). No new date key.
cross_account_guard: >
  Every new read is .eq("user_id", <the caller's id>) (getProgressSummary ctx.userId, the report's targetUserId,
  pinned by mutants T8 and T15). No write.
provider_invalidations: none (no new writer).
telemetry_op_types: >
  None new. A failed anchor read in getProgressSummary throws a fixed message (Unit C); the report's reads never throw
  and print "unavailable".
forbidden_patterns_checked: >
  A change of 0 or "N/A" on a failed read (unavailable / thrown instead); a non-positive anchor row (.gt weight_kg 0,
  and the port drops one); an unbounded read (the window is limit 7 over a 7-day range, the anchor limit 1); a signed
  zero in the text. No user id or score in the repo (public).
proposed_fix: >
  (1) day_key.dart (parseDayKey moved, re-exported) and weight_change.dart (weighIns / weightChangeText moved,
  weightChangeOver new); weightFor calls it (golden-captured on the base, unchanged). (2) _shared/weight_change.ts.
  (3) getProgressSummary: one anchor read in the same Promise.all, weight_change_kg / weight_change_text /
  weight_change_since, weight_logs_count = days in the period. (4) weekly-report/weight_block.ts: two bounded reads
  that never throw and the line that names the 7 days and the earlier day. (5) The getProgressSummary.completeDays
  parity text names the rule.
regression_test_planned: >
  test/contracts/weight_change_rule_parity_test.dart (the app's weightEntriesOf + weighIns + weightChangeOver over the
  fixture); test/features/nutrition/weight_change_golden_test.dart (weightFor's five shapes captured on the base);
  supabase/functions/_shared/weight_change_test.ts; getProgressSummary_test.ts (9 new); weekly-report/weight_block_test.ts
  (9); weekly-report/index_test.ts (the call site pin); parity_text_rules_test.ts (ON golden re-captured, OFF unchanged).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "weightFor moved onto weightChangeOver; the golden captured on the base is green before and after; flutter analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The parity test reads rows through weightEntriesOf (the Hive list every weight reader uses)." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "weight_logs (user_id, date, weight_kg) in backups/live_schema_columns.json; unique (user_id, date); no schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy and weekly-report deploy after the merge; recorded in the Live section." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron reads either path." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "Service client scoped by user_id; no policy touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the changed tool description (parity pair, ON golden re-captured) and the report's weight line." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "One fixture (weight_change_fixture.json) in the cloud row shape is run by the Dart rule and the TS port." }
impact_analysis: >
  Platform tier (ai-proxy tool + weekly-report). The coach and the weekly report state the change Nutrition History
  shows, and name the earlier weigh-in's day. The app's output is unchanged (golden). OFF
  (DISABLE_COACH_PARITY_TEXT_RULES) restores the description, not the output. Rollback: redeploy the previous ai-proxy
  and weekly-report payloads.
---

# Weight change has one rule on the server (OI-538 Landing 4e-ii-a2-i)

## What was wrong
See the symptom. In one line: three places computed a weight change three ways, and the weekly report's "week" had
no date bound.

## The fix
- `lib/core/utils/day_key.dart`: `parseDayKey` moved unchanged (re-exported by `nutrition_history.dart`).
- `lib/core/utils/weight_change.dart`: `weighIns` and `weightChangeText` moved unchanged (re-exported by
  `nutrition_history_views.dart`); `weightChangeOver(ins, from, to, keyLength:)` returns `(change, anchorKey)`.
  `weightFor` keeps its notes ("within <label>", the previous month's or an older month's name).
- `_shared/weight_change.ts`: the port; `roundChange` is the app's rounding (half away from zero, never -0).
- `getProgressSummary`: an anchor read (`.lt(date, sinceDate).gt(weight_kg, 0).order(date desc).limit(1)`) in the
  same `Promise.all`; a failed one throws; a cut window read gives no change. New fields `weight_change_text` and
  `weight_change_since` (the anchor's day); `weight_change_kg` has one decimal; `weight_logs_count` counts days.
- `weekly-report/weight_block.ts`: `readWeekWeights` (the 7 days, limit 7, and the anchor) never throws and reports
  each read's failure; `weeklyWeightLine`: "unavailable (the weigh-in read failed)", "no weigh-in in the last 7
  days", "one weigh-in (X kg), none earlier to compare", the change "since the last weigh-in before these 7 days
  (<day>)", or "(within the 7 days)". The reads live outside `index.ts` (its `.gte("date", sevenDaysAgoStr)` count
  is pinned by `week_rows_test.ts`).

## Stated
- The Dart day check accepts a year 0-99 and a signed part (`int.tryParse`), the TS one does not; the Dart list keeps
  a NaN or Infinity weight, the port drops it. The app never stores either (stated in the port's header; a TS-only
  test covers NaN / Infinity).
- The app's monthly rows use month keys (keyLength 7), the tools use day keys (10): one function, the key length is
  the period's unit.
- The snapshot's `weight_trend`, the weight alert, the nudge (`bodyweightTrendSignal`, a 28-day-mean metric) and the
  comparison screen (`stat_snapshot_service.dart` `weightDeltaKg`, a snapshot-to-snapshot difference) are 4e-ii-a2-ii.

## Mutations
21 mutants (`a2_mutate.py`: each applied by an exact single-occurrence replace, the file restored from a copy and its
sha256 checked). Every one is red by an assertion (failures in the summary, no load error), each naming its test:
- **TS port:** the anchor dropped; the anchor test `<=`; same day first wins; JS half-up rounding; -0 kept; the > 0
  filter removed (T1-T6).
- **getProgressSummary:** the anchor's `.gt(weight_kg, 0)` removed; its `.eq(user_id)` removed; its throw removed; a
  cut read still giving a change; the count including the anchor (T7-T11).
- **weekly-report:** a read error swallowed; an anchor failure read as within-week; the anchor's `.gt` removed; the
  window's `.eq(user_id)` removed (T12-T15).
- **Dart:** the "within" note lost; the previous-month note condition; `>= 2` as `>= 1`; keyLength 10 in weightFor;
  the anchor `<=`; same day first wins (D1-D6).

## B-pass fold (3 seats, no P0/P1; ledger `docs/audit/coach-parity-l4e2a2i-bpass.closure.yaml`)
- A-F1: `readWeekWeights` counts a read that returns no error and no list as failed ("unavailable", never an empty
  week). Test in `weight_block_test.ts`.
- A-F2: a cut window read keeps `weight_logs_count` as the days read (a lower bound) while the change is null. It needs
  more than 5,000 weigh-in days in one period (unique per day, 365-day maximum): no change.
- B-F1: the a2-ii scope names `bodyweightTrendSignal` and `stat_snapshot_service.dart` `weightDeltaKg` (plan header).
- B-F2: three fixture cases: rows out of date order, a day period with weigh-ins on `from` and `to`, an anchor the day
  before and a row after `to`, and a no-anchor weigh-in on `from`. The Dart side of the sort case passes through
  `weightEntriesOf`, which sorts first; the TS side pins `weighIns`' sort.
- B-F3: `weightChangeOver`'s doc says `ins` must come from `weighIns`.
- C-F1: two registry prose cites of `weekly-report/index.ts` re-mapped (316 -> 313; 378-388 / 381-387 -> 368-378 /
  371-377), read at head.
- C-F2: the `## Live` placeholder below.
- C-F3: the a1 Live section names the archive file the deploy actually wrote.
- C-F4: `related_bugs` a9c3e2 worded as the size bound.

Fold mutants (`a2_mutate_fold.py`, each applied by an exact single replace, restored from a copy, sha256 checked):
the non-list read counted as ok (1 red, the A-F1 test); the TS sort removed (1 red, the out-of-order case); the TS
`<= to` as `<` (7 red); the TS `>= from` as `>` (3 red, including the new on-`from` case). 4 of 4 red.

## Live
- PR 418 merged 2026-12-04 (merge 0a2aba3a6; CI green on the head 5ff484ae1, sweeps ran; main CI green on the merge).
  The merge waited on diagnose d4c7a1 (two tests rotted at IST midnight; not this change).
- Deployed 2026-12-04 about 00:30 IST from the tree equal to `origin/main` for `supabase/functions`
  (`emit_payload.js --auto`, `deploy_via_api.js`):
  - `ai-proxy` version 129, `verify_jwt=false`, HTTP 201; the smoke POST got the module's own 401: booted. Previous
    payload archived in the primary checkout (uncommitted) as `backups/edge_function_payloads/ai-proxy/v4_50c779e.json`.
  - `weekly-report` version 52, `verify_jwt=true`, HTTP 201; an anon-key Bearer got the module's own 401 "Invalid or
    expired token" (`weekly-report/index.ts:89`): booted. Previous payload archived as
    `backups/edge_function_payloads/weekly-report/v4_nosha.json` (the tool names it so when `--functions-dir` is
    another worktree).
  - Rollback: `node .claude/deploy_via_api.js --rollback ai-proxy previous` / `... --rollback weekly-report previous`.
- No coach call or report was made with a user token (no test-account sign-in); the outputs are covered by the Deno
  tests above.
- The device half (`weightFor` on the shared rule) reaches phones with the next app build (output unchanged, golden).
