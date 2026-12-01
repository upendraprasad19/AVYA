---
bug_id: a7e3c9
date: 2026-12-01
batch: coach-parity-l3c
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-536 / OI-538, the coach/app one-rule initiative), not
  reported by a user. After the user tapped APPLY on a list-applying coach card
  (reschedule week, hotel plan, plan rebuild, goal switch, scheduled templates,
  injury change) or dismissed one, the outcome lived only in the card and the
  pill. The model was never told it: asked "did that work?", it answered from
  its own proposal, so a reshuffle that left a completed day out, an apply that
  failed, or a card the user dismissed all read as done (or as "Not in my data
  yet"). Found on the way: an empty reshuffle or hotel plan (the preview says
  "nothing to move" / "No days to plan" and APPLY stays enabled) settled as a
  success with an empty done list, and the card said "Week reshuffled" /
  "Hotel plan generated" over an apply that changed nothing.
concept: >
  A second, missing reader. The dispatcher's result (Landing 2a: done list,
  not_applied, the failure text) had readers on the screen (card, sheet, pill)
  but none for the coach. The fix records the result once, with the card's own
  functions (toolOutcomeOf, executedMessageFor, notAppliedList), so the coach
  and the card cannot word it differently. The empty-success line is the same
  class as OI-536 (reporting more than was done), fixed with one dispatcher flag
  read by both the card and the record.
sot_registry_entry: >
  coach_recent_actions (new). coach_tool_outcome: the executedMessageFor reader
  row repointed to lib/features/ai_coach/services/executed_message.dart.
writers:
  - { file: lib/features/ai_coach/services/coach_action_log.dart, method: "CoachActionLog.record — owner captured before the action, no session = no-op, another owner refused, serialised, written through coachBoxGuarded, never throws", line: 139 }
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method: "confirm — owner and replay marker read BEFORE execute, record after the state write unless a replay", line: 69 }
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method: "reject — declined for a found pending or failed intent, unawaited, after the synchronous state write", line: 130 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_settle — nothing_changed: true on an empty, gap-free success that changed no other state; the injury call passes changedOtherState: added != null", line: 2115 }
readers:
  - { file: lib/features/ai_coach/services/coach_action_log.dart, method: "entriesForSnapshot — 24 h window and the Clear instant on one injectable clock, at_ist via istDateTimeStr", line: 207 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext — 'recent_actions': ?_getRecentActions(); in trimKeepKeys", line: 303 }
  - { file: lib/core/services/sync_service.dart, method: "compileDailySnapshot — removes recent_actions from the push", line: 1268 }
  - { file: lib/features/ai_coach/services/executed_message.dart, method: "executedMessageFor — kNothingChangedText for the flag (moved from tool_confirm_card.dart, re-exported there)", line: 23 }
  - { file: supabase/functions/_shared/write_claim_prompt.ts, method: "recentActionsAddendumFor (B-pass seat C: the one call per proxy; reads the switch once, hasRecentActions requires an entry with a string result, recentActionsAddendum)", line: 256 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "systemPrompt += recentActions.text (recentActionsAddendumFor) after the tile addendum; the size log reads its flags", line: 1219 }
  - { file: supabase/functions/ai-media-proxy/index.ts, method: "recentActionsAddendumFor(ruleOn, snapshot_json).text after the media write-claim suffix, before the snapshot fence", line: 760 }
hive_key_prefix: "coachBox recent_coach_actions"
hive_key_formula: "One fixed key recent_coach_actions holding a JSON String {\"v\":1,\"entries\":[...]}; the dispatcher's stamp key is now built by dispatchedMarkerKey(id) = intent_<id>_dispatched_at (same bytes as before)."
sync_methods: none. The key is never pushed (compileDailySnapshot removes it from the snapshot; no sync step reads coachBox for it).
restore_methods: none.
cloud_table: none (user_daily_snapshots.snapshot_json is unchanged: the key is removed before the push).
cloud_columns: none.
contract_test_path: test/contracts/coach_recent_actions_writer_to_reader_test.dart
related_bugs: [b3d5f8, 7c2e91, 90a784, 5970aa]
recurrence: >
  Not a recurrence. b3d5f8 and 7c2e91 (Landing 2a) built the on-screen half of
  OI-536 and stated "the coach is not told the result" as later work; this is
  that work. 90a784 is the write-claim rule the new addendum extends (it names
  the one sentence of that rule it replaces for a listed action). 5970aa is the
  Clear marker this record honours.
ist_handling: >
  at is stored as a UTC instant; at_ist is built by the new istDateTimeStr
  (lib/core/utils/ist_date.dart), the same istDateOf shift as istDateStr, never
  a hand-added 5:30; tested on three instants (one crossing IST midnight).
  The 24 h window and minutes_ago are instant arithmetic on one injectable
  clock.
cross_account_guard: >
  The owner is captured before the action runs and compared at record time:
  no session = silent no-op; another owner = refused (telemetry
  coach_action_log_owner_changed). The write goes through coachBoxGuarded,
  fetched at record time, so an auth / Hive disagreement refuses it too (test
  n, three cases).
provider_invalidations: >
  None. The snapshot is built per request.
telemetry_op_types: >
  coach_action_log_owner_changed (logEvent), coach_action_log_record
  (recordNonFatal reason).
forbidden_patterns_checked: >
  No widget reads Hive; the store is reached only through CoachActionLog. The
  coachBox value is a String, so every `is! Map` loop over coachBox values
  skips it (test p). No client kill switch, stated (plan 2.5): additive, the
  key is absent when empty, and the only consumer has a server switch.
proposed_fix: >
  CoachActionLog (new) records the six kToolDoneListKey types from confirm and
  reject; the snapshot sends recent_actions (absent when empty, never trimmed,
  never pushed); both proxies append recentActionsAddendum only when the
  write-claim rule is on, DISABLE_COACH_RECENT_ACTIONS_RULE is not "true" and
  the snapshot lists entries. _settle flags an empty, gap-free success that
  changed nothing else; executedMessageFor then says "No changes were made".
  dispatchedMarkerKey is the one formula for the replay stamp (four sites).
regression_test_planned: >
  test/contracts/coach_recent_actions_writer_to_reader_test.dart (new; cases a
  to s of plan 3.1 on real Hive, the real notifier, dispatcher and handlers),
  supabase/functions/_shared/write_claim_prompt_test.ts (seven new cases).
  MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "coach_action_log.dart (new), executed_message.dart (moved), pending_tool_intents_provider.dart, tool_dispatcher.dart, tool_outcome.dart, tool_intent.dart, screen.dart (marker key), ai_snapshot_builder.dart, sync_service.dart, ist_date.dart; flutter analyze --no-fatal-infos on the whole project (plan-review record)." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "New coachBox key recent_coach_actions (String value). Behavioural test writes and reads it through the real session, across close / reopen and an account switch." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No table or column touched." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "user_daily_snapshots.snapshot_json does not gain the key (compileDailySnapshot removes it; test q). No server job reads it (grep over supabase/functions: only the two proxies' addendum)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy and ai-media-proxy gain the addendum; deployed after the merge with rollback payloads first (versions recorded in the retrospective)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron reads the chat snapshot key." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: verified, evidence: "New optional secret DISABLE_COACH_RECENT_ACTIONS_RULE, absent = rule on; nothing to set." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "Gemini prompt text only." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The chat snapshot body may carry recent_actions (a list of small maps, at most ~1.4 KB sent, inside the existing 10,000-char cap; test s measures the trimmed and compacted size). The server reads it only through hasRecentActions." }
impact_analysis: >
  Platform tier (scripts/blast_radius_from_diff.dart over the changed paths;
  sync_service.dart and the proxies). The two proxy deploys follow the merge.
---

# a7e3c9: the coach is told what its last plan changes really did

## What was wrong

Landing 2a made every list-applying coach action report what it did and did not
do (`not_applied`), and made the card, the sheet and the pill show it. The
model never saw it. Its next reply answered from its own proposal.

## The fix

One record, written with the card's own functions:

- `CoachActionLog` (`lib/features/ai_coach/services/coach_action_log.dart`)
  keeps the last three outcomes (24 h) in `coachBox['recent_coach_actions']`.
  `confirm` captures the owner and reads the replay stamp before the action
  runs; `reject` records `declined` for a card that was pending or failed.
- The result is one of six values, read with the card's rules. `shown` is
  `executedMessageFor(intent, data)`, the line the card's executed state
  renders (`ToolConfirmCard._buildExecutedState`); `not_applied` is
  `notAppliedList`, the pill's words.
- The chat snapshot sends `recent_actions`; the daily push removes it.
- Both proxies append a short addendum only when the snapshot lists entries.
  It names no tool (the media proxy offers none) and tells the model that a
  listed entry is the data the write-claim rule asks for, so it answers from
  it instead of "Not in my data yet".

Found on the way: an empty reshuffle or hotel plan succeeded with nothing
done and the card said "Week reshuffled". `_settle` now flags that result
(`nothing_changed`), the card says "No changes were made", and the record says
`nothing_changed`. A goal switch and an injury that saved a profile token
changed state, so they stay `applied` with the card's line.

## Corrected on the way (plan text vs the code)

The plan said the addendum "overrides the last line of the write-claim rule".
The last line is "Say something is logged only when the snapshot ... shows it";
the conflicting sentence is the one before it ("Not in my data yet ..."). The
new Deno test's first run failed on exactly this; the addendum now names the
sentence, and the test pins that it is in both rules exactly once.

## Mutations (rule 21)

Filled in below from the runs (marker count 1 per mutant, the harness refuses
otherwise; each run against the named test file under Asia/Kolkata; the file
restored after each; a compile error is never counted).

Client mutants against `test/contracts/coach_recent_actions_writer_to_reader_test.dart` (the test also passes under
UTC and Asia/Tokyo):

| Mutant | Tests red |
|---|---|
| M01 record on replay | 1 |
| M02 replay check moved after `execute` | 12 |
| M03 partial collapsed into `applied` | 2 |
| M04 `changed_not_finished` collapsed into `failed` | 1 |
| M05 injury with no swaps: `applied` with no `shown` | 1 |
| M06 `istDateTimeStr` without the IST shift | 2 (first run NOT APPLIED: the harness's marker had the wrong indent; fixed and re-run) |
| M07 record a non-list type | 2 |
| M08 `reject` without the status check | 1 |
| M09 no 24 h filter on read | 1 |
| M10 no 24 h filter on write | 1 |
| M11 no Clear filter | 1 |
| M12 Clear boundary strict (`at` equal to the Clear instant shown) | 1 |
| M13 owner compare skipped | 2 |
| M14 write through `HiveService.coachBox` instead of `coachBoxGuarded` | 0: EQUIVALENT. `coachBox` is `coachBoxGuarded.rawBox` (`hive_service.dart:283`), which refuses during an auth / Hive disagreement too; the guarded-box test stays (it pins the refusal either way) |
| M15 emit `[]` when empty | 1 |
| M16 `recent_actions` not in the trim keep set | 1 (first run 0: the fixture's one big field was removed first, so the trim never reached `recent_actions`; a second over-budget shape of 40 fields each smaller than `recent_actions` added; re-run red) |
| M17 push not stripped | 1 |
| M18 dispatcher `nothing_changed` flag removed | 1 |
| M19 card ignores the flag | 1 |
| M20 injury `changedOtherState` dropped | 1 |
| M21 owner read at record time instead of before `execute` | 1 |
| M22 replay check reads the wrong key | 1 |
| M23 summary cut at 200 | 1 |
| M24 1,200-char loop removed | 1 |
| M25 `maxEntries` 4 | 1 |
| M26 same id not replaced | 2 |
| M27 `not_applied` not in the pill's words | 3 |
| M28 error text dropped | 2 |
| M29 `reject` records nothing | 2 (first form `if (false)` was a compile error, not counted; re-run as `declines && intentId.isEmpty`) |
| M30 `reject` records `failed` | 2 |

Server mutants against `supabase/functions/_shared/write_claim_prompt_test.ts`:

| Mutant | Tests red |
|---|---|
| D1 addendum ignores the switch | 1 |
| D2 addendum ignores the write-claim rule being off | 1 |
| D3 addendum ignores `present` | 1 |
| D4 `hasRecentActions` true for an empty list | 1 |
| D5 `hasRecentActions` without the array check | 0: EQUIVALENT (an array has no `recent_actions` property); the redundant clause was removed from the code |
| D6 switch reader case-insensitive | 1 |
| D7 media proxy without the addendum | 1 |
| D8 ai-proxy without the tile addendum before it (order) | 1 |
| D9 ai-proxy reads the switch a second time | 1 |
| D10 addendum names a tool | 1 |

## B-pass folds

Three context-blind seats on `698b97be` (review `docs/reviews/coach-parity-l3c-bpass.md`, closure
`docs/audit/coach-parity-l3c-bpass.closure.yaml`): 15 findings, no P0/P1. Code changes: the proxies' per-request
wiring is one pure helper `recentActionsAddendumFor` (seat C: six wiring mutants survived the order-only pins);
`hasRecentActions` needs an object entry with a string `result`; `reject` records a decline only for a card the user
could still apply (`isActionable`: a pending card past its hour is not a decline). Tests for every surviving bound
(clamp, cap, 24 h boundary), the IST evening date, newest first and the budget through `buildAiContext`.

| Mutant | Tests red |
|---|---|
| A7 `minutes_ago` clamp removed | 1 |
| A8 window `<` -> `<=` | 1 |
| A9 error cap 120 -> 1100 | 1 |
| A10 `reject` back to the status-only rule | 1 |
| B1 `istDateStr(ist)` (date shifted twice) | 1 |
| B2 entries reversed in the snapshot | 1 |
| B3 `recent_actions` emitted after the trim | 1 |
| B4 `t.toLocal()` for `istDateOf(t)` | 2 under TZ=UTC; 0 under TZ=Asia/Kolkata (equivalent there by construction) |
| C1 media `ruleOn` -> `true` | 1 |
| C2 media snapshot forced non-null | 1 |
| C3 helper switch read inverted | 1 |
| C4 media text forced | 1 |
| C5 ai-proxy `ruleOn` -> `true` | 1 |
| C6 log `present` hard-coded | 1 |
| C7 helper ignores `present` | 1 |
| C8 `hasRecentActions` length only | 1 |
| C9 helper reads the real env, not the injected one | 1 |
| D-R `reject` widened to every status but executed / rejected, expiry kept (delta seat) | 3, after the test-only fold |
