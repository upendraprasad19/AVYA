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
  a9c3e2 is the snapshot's weight_trend read, whose move is 4e-ii-a2-ii. Known-good fix (4e2a5c, 4e1a7c): one rule,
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
- The snapshot's `weight_trend`, the weight alert, the nudge and the comparison text are 4e-ii-a2-ii.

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
