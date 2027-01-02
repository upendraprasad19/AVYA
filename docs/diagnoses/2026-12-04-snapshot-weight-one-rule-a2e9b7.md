---
bug_id: a2e9b7
date: 2026-12-04
batch: coach-parity-l4e-ii-a2-ii-b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. On a weight question the coach
  snapshot's `weight_trend` (AiSnapshotBuilder.enrichContextForQuery) was NutritionRepository.getWeightHistory(days:
  90): a raw list of weigh-ins with no change in it, so the model worked out a weight change itself (first minus last of
  whatever list survived the trim), while Nutrition History, getProgressSummary, the weekly report and (since
  4e-ii-a2-ii-a) the device alert state it by the one rule (an anchor before the period, any age). The trim halved
  the list from its end, so the model could subtract over a shorter span than it believed. The manual's inferFrom told
  the model to "convert" from `weight_trend`.
concept: >
  A second derivation of what the app already decides (the initiative's class). The snapshot now carries the app's
  statement: `weight_trend` = {change, change_kg, since, entries}, the weight_change_rule over the 90 IST days ending
  today, the anchor from ALL weigh-ins; the manual tells the model to quote `weight_trend.change` and never to compute
  one from `entries`. getWeightHistory loses its last caller and is deleted.
sot_registry_entry: >
  weight_change_rule (reader added: the snapshot block; additional test); weight_entries (reader added: the snapshot
  block); weight_logs (the snapshot reader row repointed to the rule, behavioral test named); ai_snapshot_building
  (description: the map shape and its load-bearing key order).
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logWeight — weight_<istDate>, one per IST day", line: 165 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_weightTrendBlock — the rule over 90 IST days", line: 995 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "enrichContextForQuery weight branch", line: 528 }
  - { file: supabase/functions/_shared/captain_manual.ts, method: "PARITY_MANUAL_NEW whatTheAppSends line (inferFrom at 198)", line: 212 }
hive_key_prefix: weight_ (read only; no key or value change).
hive_key_formula: unchanged.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none read (the snapshot is built on the device; weight_logs untouched).
cloud_columns: none changed.
contract_test_path: test/contracts/snapshot_weight_trend_test.dart
related_bugs: [a2d7e4, 4e2a6c, c7d4e2, a9c3e2]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), the
  snapshot half of a2d7e4 / 4e2a6c, not a recurrence of a fixed bug. a9c3e2 is the trim the new key order is built
  for (a map is halved to its FIRST keys). Known-good fix (4e2a6c, a2d7e4): one rule, every reader through it.
ist_handling: >
  The period is IST day keys from nowWall(): today-89..today (istDateStr). The old branch read getWeightHistory, which
  compared stored dates with a device-local DateTime.now() cutoff. No new date key. The IST test pins the clock at
  20:00 UTC (01:30 IST the next day) with DateTime.utc and pre-asserts the IST day differs from the UTC day.
cross_account_guard: >
  Reads only HiveService.instance.healthBox (the user-scoped wrapper) via _hive, as before. No write.
provider_invalidations: none (no new writer).
telemetry_op_types: >
  None new. The branch keeps its catch (debugPrint), as before.
forbidden_patterns_checked: >
  A change worked out by the model from a raw list (the manual forbids it; the change is in the snapshot); a trim that
  keeps the weigh-ins and drops the change (change is the first key, entries the last); a future-dated weigh-in
  counted (to = today); DateTime.now() in a day window (nowWall); the anchor limited to the period (the rule reads all
  weigh-ins). No user id or score in the repo (public).
proposed_fix: >
  (A) `_weightTrendBlock(DateTime now)` in ai_snapshot_builder.dart; the branch keeps the literal
  `context['weight_trend'] = block;`. (B) captain_manual.ts: the scoped whatTheAppSends line and inferFrom naming
  weight_trend.change; the ON golden recaptured. (C) getWeightHistory deleted; the lib-wide pin. (D) tests. (E) the
  registry recompute and rows, docs.
regression_test_planned: >
  test/contracts/snapshot_weight_trend_test.dart (16 new, 3 of them from the B-pass fold: the clock, shape and key order, a 200-day anchor, no anchor,
  one weigh-in, none in the period, none at all, a future row, a same-day pair, the boundary, the IST clock, a
  real-builder forced trim, a synthetic double halving; fold: the query gate, a NaN row and a timed date, a clock
  just before IST midnight); ai_snapshot_budget_trim_test.dart (the enriched fixture moved
  to the map, a strict assertion); server_text_snapshot_paths_test.dart (weight_trend.change is built);
  weight_logs_writer_to_reader_test.dart (repointed to the builder, presence only); bodyweight_trend_nudge_test.dart
  (the getWeightHistory pin widened to every Dart file under lib/); supabase/functions/_shared/parity_text_rules_test.ts
  (the recaptured golden).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "_weightTrendBlock; getWeightHistory deleted; flutter analyze clean; targeted tests green; mutants below." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Reads weightEntriesOf over healthBox.toMap() through deviceWeighIns; tests seed through logWeight and direct weight_log puts." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server read." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "captain_manual.ts changes the manual bundled by ai-proxy and weekly-report; both redeployed from a tree equal to origin/main after the merge (Live section)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron reads the manual's snapshot line." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the snapshot and the manual: a change stated by the app instead of a list to subtract." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "server_text_snapshot_paths_test builds the snapshot through the app's writers and resolves weight_trend.change and weight_trend.entries named by the manual." }
impact_analysis: >
  Platform tier (ai_snapshot_builder.dart, captain_manual.ts). The coach quotes the change Nutrition History states for
  the same days. The snapshot half reaches phones with the next app build; an older app sends the old list, and the
  manual line then reads "when weight_trend has no change, the snapshot states no weight change" (the model points to
  getProgressSummary). Rollback: revert the merge and redeploy the previous ai-proxy / weekly-report payloads.
---

# The coach snapshot states weight change by the one rule (OI-538 Landing 4e-ii-a2-ii-b)

## What was wrong
See the symptom. In one line: on a weight question the snapshot gave the model a list to subtract, while every other
surface states the change by the app's rule.

## The fix
- `AiSnapshotBuilder._weightTrendBlock(DateTime now)`: `deviceWeighIns(healthBox.toMap())`; period
  `istDateStr(now - 89 days)`..`istDateStr(now)`; `entries` = the weigh-ins in the period; `weightChangeOver(all, from,
  to, keyLength: 10)`; the map `{change: weightChangeLine, change_kg: roundChange, since: fromKey, entries}` in that
  order, `{entries}` with no change, null with nothing in the period. The branch calls it with `nowWall()`.
- `captain_manual.ts` (`PARITY_MANUAL_NEW`): `whatTheAppSends` gains "- weight_trend (when present): quote
  weight_trend.change as written ...; never work a change out of weight_trend.entries; when weight_trend has no change,
  the snapshot states no weight change (getProgressSummary's weight_change_text gives one for a period)."; `inferFrom`
  names `weight_trend.change`. The OFF strings (`parity_text_legacy.ts`) are unchanged. The ON golden
  (`parity_texts_on_3d_iii.json`) was recaptured: its diff touches only `manual_new.inferFrom` and
  `manual_new.whatTheAppSends`.
- `NutritionRepository.getWeightHistory` deleted (no caller left).
- `ai_service.dart`: the two `_compactContext` comments say "90-day weight change + weigh-ins".

## Stated
- An older app build sends the old list; the new manual line then tells the model there is no change in the snapshot
  and points to getProgressSummary, which states one by the same rule. No server reader needs the new shape.
- With `DISABLE_COACH_PARITY_TEXT_RULES=true` a new app's map reaches the OFF manual ("convert from weight_trend", no
  new line): the model may then work a change out of `entries`, which is the behaviour before this diff, not a new
  failure (B-pass B-F2).
- weekly-report bundles the same manual but has no snapshot and no tool loop; the line is conditional ("when
  present"), and the report states the weight change from its own `weight_block.ts` by the same rule. The older
  `whatTheAppSends` lines are inert there in the same way (B-pass B-F1).
- The period is 90 IST days (the old read was 90 device days by instant); the anchor can be of any age.
- The trim pin's window (`ai_snapshot_budget_trim_test.dart`, 6000 chars from `enrichContextForQuery(`): the return is
  now at offset 4989 (was 5025), a margin of 1011.
- `_compactContext` (ai_service.dart) drops `weight_trend` whole at step 3, as before; `trimSnapshotToBudget` halves it
  (change kept).

## Mutations
11 mutants (`a2b_mut.py`: each applied by an exact single-occurrence replace, the file restored from a copy and
compared byte for byte):
- change not first (entries before change): RED (2: shape, forced trim).
- `since` = `anchorKey`: RED (2).
- the rule over the period's weigh-ins only (`inPeriod`): RED (3).
- `<= to` dropped (a future weigh-in kept): RED (1).
- period 89 -> 90: RED (2); 89 -> 88: RED (2).
- `to` as the UTC date: RED (1, the IST test).
- the branch reading `DateTime.now()` instead of `nowWall()`: RED (3).
- the manual line removed: RED in parity_text_rules_test.ts (1, the golden); SURVIVED in
  server_text_snapshot_paths_test.dart, as expected (removing a text cannot make a path fail to resolve; the golden is
  the pin for the wording).
- `getWeightHistory` restored in nutrition_repository.dart: RED (1, the lib-wide pin).

## B-pass fold (3 seats, no P0/P1; review `docs/reviews/l4e2a2iib-snapshot-weight-bpass.md`, ledger `docs/audit/coach-parity-l4e2a2iib-bpass.closure.yaml`)
- A-F1: a test that "what is my weight" (no history phrase) and "how is my sleep this week" (no weight word) build no
  `weight_trend`, and the control question does.
- A-F2: a test with a NaN weight row (dropped) and a `<day>T09:00:00` row (counted as its day); `jsonEncode` of the
  block succeeds.
- A-F3: a clock at 23:59 IST (18:29 UTC): a weigh-in on the next IST day is not an entry.
- C-F1 / C-F2: two stale `ai_snapshot_builder.dart:NNN` prose cites (ai-coach-detail.md, a sync_service.dart comment)
  now name the method. C-F3: the plan-review record's round count (4) explained. C-F4: the weight_logs presence pin
  asserts `weightChangeLine(`. C-F5: the manual cite is the edited line.
- B-F1 / B-F2: answered in "Stated".

Fold mutants (same runner, exact single replace, restored and compared): the gate's history half dropped (1 red), the
gate's keyword half dropped (1 red), `deviceWeighIns` replaced by a raw `weightEntriesOf` list (2 red).

## CI fold (PR 423, run 47203644072: Unit Tests shard 2/4 red)
`test/contracts/nutrition_repository_clock_seam_test.dart` (diagnose d4c7a1, a file this batch never opened) counts the
`final now = nowWall();` reads in `NutritionRepository`: 5 expected, 4 found, because `getWeightHistory` was one of the
five. The count is now 4 with a comment naming the deletion (a repoint: the method it counted no longer exists; the
`DateTime.now(` ban is unchanged). The same pitfall as CLAUDE.md 4.9 "Extracting or moving code breaks source-grep
contracts in files you never touched": the plan swept `test/` for `getWeightHistory` and the weight branch, not for pins
on `nutrition_repository.dart` as a FILE. Mutant: the deleted block restored verbatim from the base (5 seam reads):
the clock-seam pin RED (1) and the lib-wide `getWeightHistory` pin RED (1).

## Live
- **Merged** PR #423 as `7b6c9906f` (2026-12-04; head `f2ee62eb`, CI green, the plan-review record gate PASS on the
  merge commit).
- **Deployed** from the merged tree (`git diff --name-only HEAD origin/main -- supabase/functions` empty; `deno check`
  first; `emit_payload.js --auto` + `deploy_via_api.js`, `--yes`): `ai-proxy` v130 (was v129, `verify_jwt=false`) and
  `weekly-report` v53 (was v52, `verify_jwt=true`), both HTTP 201; smoke 401 each (reachable).
- **Boot check** (`weekly-report`, an anon-key Bearer): HTTP 401 `{"error":"Invalid or expired token"}`, the module's
  own `getUser` refusal, so the new bundle boots (a 503 would mean it does not).
- **Rollback:** `node .claude/deploy_via_api.js --rollback ai-proxy <previous sha>` / `weekly-report` (payloads archived
  under `backups/edge_function_payloads/<fn>/`); the app half reaches phones with the next build.

