---
paths:
  - "_shared/client_capabilities.ts"
  - "_shared/completion_tile_routing.ts"
  - "_shared/day_swap_routing.ts"
  - "_shared/tool-loop.ts"
  - "_shared/tools/registry.ts"
  - "_shared/tools/types.ts"
  - "_shared/tools/workout/requestCompletionTile.ts"
  - "_shared/tools/workout/swapWorkoutDays.ts"
  - "ai-proxy/index.ts"
  - "consume-day-swap/**"
---

# Day swaps: consume-day-swap and capability-gated tools

## `consume-day-swap` (day-swapper + sync-load batch)

The ONE call site of quota key `day_swap`. Input `{ week_start: "YYYY-MM-DD" }` (an IST Monday); output `{ allowed, used, limit, pro }` or `{ error, request_id }` (`pro` = the tier `limit` belongs to, added by `replyWithTier`). **Read mode (OI-287, `read_mode.ts`):** input `{ mode: "read" }` with NO `week_start` (a function without the mode answers that 400 `missing_week_start` and spends nothing, so any rollout order is safe); output `{ limit, pro, weeks: { "<IST Monday>": used } }` for the current IST week and later; `readAllowance` selects the caller's own `day_swap` rows (`.eq("user_id")` + `.eq("quota_key")` on the service-role client, `.gte` a UTC instant, `.limit(20)`), reports `used` RAW (never capped) and spends nothing; the branch in `index.ts` returns before validation and before the one `consume_quota` call. The read mode lives in its own file because `index.ts` / `logic.ts` are line-pinned by `server_constants_parity_test.dart`; it calls `limitForTier`, never a second tier rule. Pins: `consume-day-swap/read_mode_test.ts` (behavioural, a recording fake client), `test/contracts/day_swap_allowance_read_wiring_test.dart`. `verify_jwt: true`, authenticates via `supabase.auth.getUser(token)` (CLAUDE.md §4.4 rule 9), then calls `consume_quota` (migration 130, EXECUTE revoked from PUBLIC) with `p_quota_key='day_swap'`, `p_window_start=<IST Monday 00:00 +05:30>`, `p_limit` 1 (free) / 3 (PRO), re-derived server-side from the caller's subscription row (`isProUser`), never from the request body.

`index.ts` is a thin `serve()` shell; every pure piece (`validateWeekStart`, `windowStartIso`,
`mapQuotaResult`, quota-key/limit constants) lives in `logic.ts` with `logic_test.ts` — the pattern for any
new EF whose validation/mapping is worth testing directly. `_shared/day_swap_routing.ts` picks the ONE
Captain-Manual block by `(isPro, capabilities)`; full routing contract and `client_capabilities.ts` parsing
rules are in `lib/features/ai_coach/CLAUDE.md` `coach_swap_workout_days`. A capability-gated tool needs
BOTH checks: the OFFER-time filter (`allTools(isPro, capabilities)` in `registry.ts`) AND the EXECUTION-time
re-check in `tool-loop.ts` (`capability_blocked` / `capability_required`) — the model can emit a
functionCall BY NAME for a tool it was never offered. Write `requiresCapability` as a string LITERAL:
`check_ai_tool_dispatcher_coverage.dart` reads only literals and fails closed on anything else (S3). The
second gated tool, `requestCompletionTile` (capability `request_completion_tile`), is an AUTO-RUN intent:
the tool loop records the call and pushes one intent after the loop (`tile_requested` / `not_needed`), the
block and the addendum come from `_shared/completion_tile_routing.ts`, and the kill switch
`DISABLE_COMPLETION_TILE_TOOL` (exactly `true`, read once per request in `ai-proxy`) removes the capability
before anything reads it.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `day_swap_allowance` (server half) | `consume-day-swap/index.ts` — one atomic `consume_quota('day_swap', <IST Monday window>, limit)`, called AFTER the phone's optimistic +1 (see `lib/core/services/CLAUDE.md`) | `DaySwapAllowance._consume` background reply; `mapQuotaResult` (`logic.ts`) → `{allowed, used, limit}` plus `pro` (`replyWithTier`). The read mode (`read_mode.ts`, OI-287) answers `DaySwapAllowance.refreshFromServer`: counts only, no unit spent. The call passes `spendsQuotaPerCall: true` (OI-414): a gateway 502/503/504 is thrown on the first answer and never sent again, so the phone count runs ahead of the server by one per failed call that did not reach the handler. |
