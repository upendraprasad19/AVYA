---
paths:
  - "_shared/ai_limits.ts"
  - "_shared/ai_proxy_input_limits.ts"
  - "_shared/chat_dedup.ts"
  - "_shared/chat_turn_limit.ts"
  - "_shared/founder_digest_content.ts"
  - "_shared/gemini.ts"
  - "_shared/pg_text.ts"
  - "_shared/prediction_handler.ts"
  - "_shared/prediction_quota_switch.ts"
  - "_shared/request_replay.ts"
  - "_shared/request_replay_db.ts"
  - "_shared/tool-loop.ts"
  - "ai-proxy-pro/**"
  - "ai-proxy/**"
---

# The AI proxy: request types, daily caps, replay, chat guards

## AI Architecture (canonical)

| Function | Model | Tier | Notes |
|---|---|---|---|
| `ai-proxy` | Gemini 3.1 Flash Lite (`MODEL_FLASH` chat/food/prediction, `MODEL_FLASH_LITE` vision types — one slug today) | Chat: free 7/day until the free weeks of AI end (`free_ai_doors`), PRO 20/day (not unlimited); numbers in `_shared/ai_limits.ts` | Single chat entry, and the ONLY host of the food/scan/cart AI. Inserts placeholder row BEFORE Gemini call (rate-limit trigger SoT). 60s client dedup + placeholder dedup + 3-strike circuit breaker. Per-`type` routing table below. |

### `ai-proxy` request types (NOT separate Edge Functions)

Source of truth: `supabase/functions/ai-proxy/index.ts:13-21` (the function's own header).
Client call sites are all `SupabaseService.callFunction(AppConstants.aiProxyFunction, …)`.

| `type` | Model | Cap | Client call site |
|---|---|---|---|
| `food_text_analysis` | `gemini-3.1-flash-lite`, JSON mode | 10/day free · 200/day PRO — enforced atomically by the `trg_food_text_rate_limit` Postgres trigger (live definition migration 129; read the cap from the HIGHEST-numbered migration defining the function), which raises `food_text_daily_limit_reached` (SQLSTATE P0001) → 429 | `lib/features/nutrition/providers/nutrition_provider.dart` `AiBreakdownNotifier.analyse`; since programme step 6c a second client call site, `lib/features/nutrition/services/custom_food_estimator.dart` `CustomFoodEstimator.estimate` (the custom food sheet's "Estimate with AI", same body, one unit) |
| `scan_meal` | `gemini-3.1-flash-lite` (vision), JSON mode | **COMBINED with `cart_auditor` (free 4/day, PRO 20/day since migration 153)** — one shared budget, not two independent caps (OI-46; 15→20 by migration 114). Enforced atomically by `trg_vision_analysis_rate_limit` (live definition migration 129, quota_key `vision_analysis`), which raises `vision_analysis_daily_limit_reached` (SQLSTATE P0001) → 429. | `nutrition_provider.dart` `ScanMealNotifier.scanImage` |
| `cart_auditor` | `gemini-3.1-flash-lite` (vision), JSON mode | **COMBINED with `scan_meal` (free 4/day, PRO 20/day)** — same shared budget as above, same trigger. | `nutrition_provider.dart` `CartAuditorNotifier.analyseCart`; the reply shape is the `cart_auditor_reply_shape` row in `.claude/rules/food.md` (OI-553) |

`prediction` (`gemini-3.1-flash-lite`, JSON mode) — 3/day per user on `usage_counters` quota_key `prediction_daily`, consumed by `_shared/prediction_handler.ts` BEFORE Gemini (fail-closed on a ledger error, 429 at the cap, non-retried 500 on Gemini failure); server-owned system prompt — the request's `context.system_prompt` is ignored. Kill switch: secret `DISABLE_PREDICTION_QUOTA=true` skips the ledger only (read per call; name/rule in `_shared/prediction_quota_switch.ts`, also read by the founder digest). Client: `AiService.predict`; automatic refreshes get one attempt per IST day (`PredictionAttemptGate`); only a 429 with `code: RATE_LIMITED` reads as the daily limit. Request-size limits for every `type` are validated once by `_shared/ai_proxy_input_limits.ts`.

Chat (`type` omitted or `"chat"`, `channel='app'` in `ai_coach_interactions`) is free 7/day until the free weeks of AI end ·
PRO 20/day — enforced atomically by `trg_chat_app_rate_limit` (live definition migration 153: counts ONLY the `model_used='pending'` reservation row, so PRO media rows on channel `app` spend no chat unit; created by 111, usage_counters since 129), which raises
`chat_app_daily_limit_reached` (SQLSTATE P0001) → 429. All three triggers (food_text, chat, vision)
use the insert-first "reservation" pattern: the row is inserted (or updated) BEFORE calling Gemini,
so a capped request never pays for a model call it can't keep — Edge Function catches the trigger's
error message substring and maps it to a 429 without ever reaching `geminiChat()`.

Note `scan_meal` — the `type` is NOT `food-scan-analysis`; the old table named a slug that
never existed on either side of the wire.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `ai_request_replay` (OI-428, diagnose `5b1e0a`, plan `docs/plans/ai-gateway-retry-no-double-spend.md`) | the app sends ONE `client_request_id` (`req_` + 20 hex) per tap in the body of `food_text_analysis`, `scan_meal` and `cart_auditor`; `ai-proxy` (behind the ENABLING secret `ENABLE_REQUEST_REPLAY`, exactly `"true"`, default OFF) looks the rows of that id up through `_shared/request_replay_db.ts` `lookupRequestRows`, asks the pure `_shared/request_replay.ts` `resolveRequestReplay`, and reserves with a PLAIN INSERT that carries the id (migration 204: columns `client_request_id`, `replay_body`, UNIQUE partial index `(user_id, channel, client_request_id)`); the success stamp writes the envelope `{h, b}` into `replay_body` (the `"success"` stamp text is unchanged, pinned elsewhere) | a re-send of the same tap: the first run's exact bytes (200, header `X-Request-Replay: 1`), 409 `in_progress` (scan, cart; food falls through to the 60 s pending dedup), 409 `refused` (a failure stamp, a different input, an unreadable envelope, a pending row older than 150 s). A second INSERT of one id raises 23505, the trigger's unit is rolled back with the statement, and the handler answers from the first run, never the model. **The reservation INSERT must never be an upsert / ON CONFLICT DO NOTHING** (it keeps the unit: harness C14). A failed lookup is "no id" (today's path); a missing column falls back to the id-less INSERT. A failure stamp of an id'd request is conditional on `model_used = 'pending'`. Client: `callFunction(maxColdStartRetries: 1)` (`lib/core/services/CLAUDE.md`). Pins: `_shared/request_replay_test.ts`, `_shared/request_replay_db_test.ts`, `test/contracts/ai_request_replay_wiring_test.dart`, `request_id_pattern_triple_test.dart`, docker harness `test/sql/ai_request_replay_local.sh` (36 cases). The promise is "at most one unit per tap with replay live", not "a gateway error never costs a unit". |
| `ai_proxy_placeholder_resolution` | `ai-proxy/index.ts` inserts placeholder row → calls Gemini → updates row | client-side dedup checks placeholder before issuing new request. |
| `food_text_analysis_daily_cap` | `trg_food_text_rate_limit` trigger (live def migration 129) on `ai_coach_interactions`, quota_key `food_text` | `ai-proxy` renders the 429 from `FOOD_TEXT_FREE_DAILY_CAP`/`FOOD_TEXT_PRO_DAILY_CAP` (pinned by `food_text_analysis_daily_cap_writer_to_reader_test.dart`). |
| `chat_app_daily_cap` | `trg_chat_app_rate_limit` trigger (live def migration 129, PRO-aware), channel='app', quota_key `chat_app` | `ai-proxy` catches `chat_app_daily_limit_reached` → 429; client maps to "Daily message limit reached". |
| `vision_analysis_daily_cap` | `trg_vision_analysis_rate_limit` trigger (live def migration 153: free 4 / PRO 20), quota_key `vision_analysis`, channels `scan_meal`+`cart_auditor` — one shared budget | `ai-proxy` catches `vision_analysis_daily_limit_reached` → 429. |
| `coach_pending_guard` / `chat_turn_limit` (scale 2c, `d7c41e`) | `ai-proxy` chat: `recentRowVerdict` (`_shared/chat_dedup.ts`) answers 503 `in_progress` for a `pending` row of the same words up to 75 s old; the row is found by `recentRowOfMessage`, which compares the words in the function: a person's text never goes into the address of a request without a bound (OI-757, `c757d4`); `chatDeadlineAt` (`_shared/chat_turn_limit.ts`) ends the tool loop 45 s after the request (60 s at the latest). Every new model call or tool inside the loop must take its limit from `deadlineAtMs`. Switches `DISABLE_CHAT_PENDING_GUARD`, `DISABLE_CHAT_TURN_LIMIT` (`true`). | Out of time = a transport failure: apology + refund; a queued card keeps its text. |
| `text_the_database_takes` (server half, OI-751, `e7a4d1`) | `ai-proxy` and `ai-media-proxy` clean the whole request ONCE, as they read it: `pgSafeJson(await req.json())` (`_shared/pg_text.ts`), before any text of it is checked, stored or sent on. A cut of a stored text is `cutText`, never `slice(0, n)` | every insert of a user's text. The app's rule is `lib/core/utils/pg_text.dart`, one fixture `_shared/testdata/pg_text_fixture.json`. Pin: `_shared/pg_text_test.ts`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| food_text_analysis 429 when user is below daily cap | Trigger `trg_food_text_rate_limit` (live def migration 129) enforces 10/day free / 200/day PRO atomically; read the cap from the HIGHEST-numbered migration defining it. Insert-first: `ai-proxy` inserts a placeholder BEFORE Gemini; on `food_text_daily_limit_reached` (P0001) return 429. Do NOT re-add a check-then-insert pre-check. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
