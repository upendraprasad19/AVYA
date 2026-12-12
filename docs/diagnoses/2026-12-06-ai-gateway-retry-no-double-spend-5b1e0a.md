---
bug_id: 5b1e0a
date: 2026-12-06
batch: oi428-gateway-retry-no-double-spend
tier: l_fix
status: in_progress
blast_radius: platform
symptom: >
  OI-428 (founder decision 2026-12-06: "a request that failed at the gateway (502/503/504) does not use up a daily
  unit; the retry is sent once and only a send that returned a result counts"). One tap on a food-text estimate, a
  scan or a cart audit reaches `ai-proxy`; the shared client wrapper `SupabaseService.callFunction` sends the call
  again after 2 s, 6 s and 12 s whenever the gateway answers 502, 503 or 504 (cold-start retry). The unit is spent
  by a BEFORE INSERT trigger of the reservation row (`trg_food_text_rate_limit`, `trg_vision_analysis_rate_limit`),
  so when the gateway answers AFTER the handler already ran, every re-send inserts a second reservation row and spends
  a second unit: a free user with 4 vision units can lose 2 to one photo. The same class was closed for the promo check
  and the day swap by sending those calls once (a6d2f9); those two have no result worth waiting for, these three do
  (the user wants the answer, so a single send would turn every cold start into a visible failure).
concept: gateway_error_resend_spends_quota
sot_registry_entry: ai_request_replay
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "insertFood: the food reservation INSERT (the trigger spends the unit; plain INSERT carrying the id; lookup, 23505 re-resolve, column-missing fallback)", line: 507 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "insertVision: the scan / cart reservation INSERT (the vision trigger spends the unit; same shape)", line: 787 }
  - { file: lib/core/services/supabase_service.dart, method: "SupabaseService.retryColdStart: the loop that sends the call again; the cap, the last-ladder-entry wait and the handler-answered gate (the fix)", line: 703 }
readers:
  - { file: lib/core/services/gateway_retry_plan.dart, method_or_widget: "GatewayRetryPlan.forTap: ONE id per tap and the cap value; the only place a call site gets either", line: 53 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: "AiBreakdownNotifier.analyse (food), ScanMealNotifier.scanImage, CartAuditorNotifier.analyseCart: each builds one plan per tap and passes the id in the body", line: 746 }
  - { file: lib/features/nutrition/services/custom_food_estimator.dart, method_or_widget: "CustomFoodEstimator.estimate: the custom food sheet's estimate, same body, one plan per tap", line: 136 }
  - { file: supabase/functions/_shared/request_replay.ts, method_or_widget: "resolveRequestReplay: decides fresh / replay / in_progress / refused from the rows stored for the id", line: 98 }
hive_key_prefix: "configBox['disable_gateway_retry_cap'] (local kill switch, default engaged); no other Hive state"
hive_key_formula: "none (the request id is minted per tap and lives only in memory and in the request body)"
sync_methods: []
restore_methods: [ "client_request_id and replay_body ride along in a user snapshot restore of ai_coach_interactions rows; harmless (a restored row only ever answers its own user's re-send of the same id)" ]
cloud_table: ai_coach_interactions
cloud_columns: [client_request_id, replay_body]
contract_test_path: test/contracts/gateway_retry_cap_loopback_test.dart
ist_handling: []  # no date key is read or written; the quota window is the triggers' own IST day, unchanged
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [edge_function_retry_cap_reached]
cross_account_guard: "the replay lookup filters user_id and channel, and the resolver drops any other user's or channel's row; the unique index is per (user, channel, id), so one user's id can never collide with another's"
forbidden_patterns_checked: >
  No Supabase or Hive call from a widget (the plan lives in core/services); no new Hive box; the secret
  `ENABLE_REQUEST_REPLAY` is an ENABLING switch, default OFF (CLAUDE.md 4.6, ship dark): with it off the server
  behaves as today and an id in the body is ignored; the client cap has its own local switch and is engaged by
  default. `fromEnvironment` is not used. No upsert / ON CONFLICT on the reservation INSERT (a duplicate keeps its unit
  under an upsert, harness case C14; pinned by `test/contracts/ai_request_replay_wiring_test.dart`). The 409 answers are expected answers with their
  own copy and no recordNonFatal.
proposed_fix: >
  Two halves with one invariant: ONE client_request_id spends AT MOST ONE unit per (user, channel). Client: one id per
  tap (`req_` + 20 lowercase hex, `newRequestId`) sent in the body on every send; `callFunction(maxColdStartRetries: 1)`
  re-sends a gateway-shaped failure once, after the LAST ladder wait (12 s); a failure the handler itself wrote (a
  FunctionException with a Map body carrying a String `error`, not a relay error) is thrown at once, never re-sent; a
  status-0 failure is never re-sent; the cap is one local switch away. Server (`ai-proxy`, behind `ENABLE_REQUEST_REPLAY`, wired on this branch, NOT yet deployed):
  the reservation INSERT (a plain INSERT, never an upsert) carries the id; a re-send is answered from the first run (replay of the stored exact response
  text in `replay_body`), 409 `in_progress` while the first run works, 409 `refused` for anything else, or runs fresh;
  the invariant is made structural by the UNIQUE partial index (user_id, channel, client_request_id) WHERE the id is
  not null: a second plain INSERT of one id raises 23505 and the statement's own transaction rolls the trigger's
  consume_quota back (harness C5, C5d with two real sessions). Migration: two nullable columns, a CHECK on the id format, the
  unique partial index; metadata-only, lock_timeout 5 s, inline rollback (`supabase/migrations/204_ai_request_replay_columns.sql`, applied live 2026-12-06, cloud version 20261206165956).
regression_test_planned: >
  Client (this commit): test/contracts/gateway_retry_cap_behavioral_test.dart (isHandlerAnswered table, the cap, the
  plan), test/contracts/gateway_retry_cap_loopback_test.dart (18 loopback tests through the real AiBreakdownNotifier,
  ScanMealNotifier, CartAuditorNotifier and CustomFoodEstimator default caller: sends counted per
  /functions/v1/ai-proxy), test/core/request_id_test.dart, the estimator behavioural test. Server resolver:
  supabase/functions/_shared/request_replay_test.ts (12 tests). Migration: test/sql/ai_request_replay_local.sh (36 cases
  in a throwaway supabase/postgres container: the unit count after a duplicate id, caps, no-id rows, the stamp UPDATE,
  byte-identical old rows, survival of the old structure, idempotence, the rollback, an upsert spending a second unit,
  lock_timeout with a blocker, two real sessions racing one id). The three copies of the id regex are tied by
  test/contracts/request_id_pattern_triple_test.dart. MUTATION PROOF (SELF-ATTESTED, scratchpad harness, not
  committed): client M1-M6 each red; resolver 8 of 8 mutants red; SQL 5 mutants red from the first harness plus two new
  ones (no lock_timeout reddens C15a and C15b; a rollback that also drops the old client_key index reddens C13c); a
  discarded no-op mutant (appending an empty string) is noted as equivalent. The server side adds request_replay_db_test.ts (7 tests: the query shape, a failed lookup is "no id", the 23505 and missing-column classifiers, the replay bytes, the 409 bodies, the switch) and the Dart wiring pin test/contracts/ai_request_replay_wiring_test.dart (8 tests: lookup before the INSERT and before any reservation is opened, no upsert in code, the exact "success" stamp text twice, failure stamps conditional on pending, the secret read in ONE place). MUTATION (SELF-ATTESTED): 6 mutants of request_replay_db.ts all red in its test; 4 mutants of ai-proxy/index.ts (food upsert, vision failure stamp unconditional, scan success text changed, a vision answer ignored) all red in the wiring pin. Two existing source pins were REPOINTED, not loosened: saved_food_values_ai_proxy_wiring_test (the food window grew by the added code) and vision_analysis_daily_cap_test (the reservation call is now insertVision(true)). A counted-INSERT test over real supabase-js was not written: a fake PostgREST cannot run the quota trigger, so the unit count is proven only in the docker harness.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "callFunction cap, GatewayRetryPlan, three notifier call sites, the estimator; 34 new Dart tests plus the existing retry, estimator and counter tests green; whole-project flutter analyze has no errors." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "live ai_coach_interactions columns, the three BEFORE INSERT quota triggers and consume_quota read via information_schema / pg_trigger / pg_proc (SELECT only, 2026-12-06); the draft applies to a fixture of that shape and its structure survives apply and rollback (harness C11c, C13c); the SQL review seat found no P0." }
  - { tier: 5, name: migrations_applied, status: verified, evidence: "migration 204 applied live 2026-12-06 on the founder's explicit go, cloud version 20261206165956 (list_migrations before: latest 203 community_vote_integrity); the backups/applied_migrations.json entry (Gate 39 passes) and the regenerated backups/live_schema_columns.json are in the same commit; read back live: both columns text and nullable, the unique partial index and the CHECK as written, 0 rows filled of 403." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy index.ts wiring plus _shared/request_replay_db.ts; deno check clean; the existing ai-proxy and _shared Deno suites (1590 tests) green plus 7 new; DEPLOYED 2026-12-06 on the founder's explicit go (this deploy only; the switch was turned ON afterwards on a separate go, see tier 12): ai-proxy v134 to v135 via emit_payload + deploy_via_api from this branch (tree = main 9c4fcbbaa, the live v134 source, plus the OI-428 files only: `git diff 9c4fcbbaa HEAD -- supabase/functions` lists nothing else), verify_jwt false as before, ENABLE_REQUEST_REPLAY NOT set (off). Smoke: the deploy script's own 401 and an anon-key POST answered the handler's own `Invalid or expired token` 401 (booted, not 503). A real-user-token smoke was NOT run (no test-account token in this session): it belongs to the switch-on live proof, which needs one. Rollback: `node .claude/deploy_via_api.js --rollback ai-proxy 9c4fcbbaa --yes` (the source of v134)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "LIVE PROOF 2026-12-06 on the founder's explicit go (temp test user, deleted afterwards: auth user, users row, 5 interactions and the counter all gone, ai_coach_interactions back to 403 rows): ENABLE_REQUEST_REPLAY set to true on dedsavbjuwgarrhphgnl via the Management API secrets endpoint (name verified, value never printed). CONTROL with the switch OFF: one id sent twice spent 2 food units and stored no id (rows_with_id 0): the old behaviour, and OFF ignores the id. SWITCH ON: id A first = 200, 1 unit; id A re-sent = 200 with header X-Request-Replay: 1 and byte-identical body (222 bytes), 0 units; id A with a different text = 409 refused, 0 units; new id B = 200, 1 unit; no id = 200, 1 unit; counters 2 to 5, rows 5 (A and B carry client_request_id and a replay_body, the others none). NOT proven live: scan_meal and cart_auditor (same code shape, harness and wiring pins only), a gateway 502 after the handler ran (needs the APK build and a real cold start), and a real PRO user." }
impact_analysis: >
  Stated limits (each becomes an OI or closure entry in commit B): (1) A handler-written 502 / 500 (a body with a String
  `error`) is never re-sent while the cap is engaged; the old transient-500 recovery at these four call sites is gone
  on purpose (it could not be told apart from a unit-spending failure). (2) The promise is "at most one unit per tap
  with the server replay live", NOT the founder's literal sentence: a gateway failure BEFORE the handler ran still
  costs nothing, a gateway failure AFTER it ran costs one unit and the re-send is answered from the stored result. With
  replay OFF, the cap alone still bounds the damage to two sends. (3) A worker that dies leaves a `pending` row for 150 s
  (then `refused`); the sweep is an OI. (4) A tap after a failed one is a NEW tap with a new id (the id is not kept across
  a user re-tap); an OI. (5) Old app builds send no id and behave as today. (6) 409 `in_progress` for scan and cart makes
  no server wait; an OI. (7) Four separate live steps, each its own founder go: the migration, the ai-proxy deploy with
  the switch off, ENABLE_REQUEST_REPLAY plus a live proof, and the APK. (8) B-pass (docs/reviews/oi-428-gateway-retry-bpass.md): a FOOD `in_progress` that hits the 60 s pending dedup still makes a second model call for the same tap (no second unit: the reused row owns the unit); "no model call after in_progress" holds for scan and cart only. The failure stamp of an id'd request, or of a reused row, is conditional on `model_used IN ('pending','failed_gemini')` (the refund RPC latches `failed_gemini` first, the stamp then adds the text), so a late failure never overwrites a finished success. (9) The one capped re-send waits the LAST ladder step (12 s): a cold start under 12 s costs 12 s where the old ladder recovered after 2 s, and one over about 12 s fails after two sends where the old ladder had four; the recovery rate of the c01d57 case is not measured.
related_bugs: [a6d2f9]
recurrence: >
  Recurrence of the class closed by a6d2f9 / OI-414 (a gateway re-send spends a unit): that fix sends the call ONCE
  (`spendsQuotaPerCall`) because the promo check and the swap have no result to wait for. These three request types
  need the result, so the known-good fix (never re-send blindly) is extended with a keyed replay instead of a
  single send. The loop-guard tests (retry_loop_guard_test, edge_function_503_retry_test, the spends-quota source pins)
  stay green and pin the shape.
---

# A gateway re-send of one tap no longer spends a second daily unit (OI-428)

## Writer / reader map

See the front matter. Before: a tap could send an AI request up to four times; each send that reached the handler
inserted its own reservation row and the BEFORE INSERT trigger spent a unit per row. After: one id per tap, a single
capped re-send, and (commit B, behind a server switch) a unique index that makes a second spend of one id impossible
and a replay that answers the re-send from the first result.

## What review found

Three plan-review rounds (P1 count 8, 7, 2) shaped the design: the stored response lives in its own column rather than in
a rolling context, the invariant is a database index, the handler-answered rule decides what is never re-sent, the
409 answers are expected answers, the server switch is an enabling secret (default OFF), and the rollout order is forced by the
migration rules. The SQL seat found no P0 and one P1 (this document did not exist yet) plus harness weaknesses that
are fixed here: a comparison that compared nothing (C11), survival of the old structure (C11c, C13c), the missing
lock_timeout case (C15), the missing true two-session race (C5d) and the missing upsert case (C14).
