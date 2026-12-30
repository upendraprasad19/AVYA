---
paths:
  - "_shared/gemini.ts"
  - "_shared/gemini_failure_alert.ts"
  - "_shared/prediction_handler.ts"
  - "_shared/sanitize_for_prompt.ts"
  - "_shared/tool-loop.ts"
  - "ai-media-proxy/index.ts"
  - "ai-proxy/index.ts"
  - "assess-body-composition/index.ts"
  - "assess-body-composition/scan_gate.ts"
  - "daily-snapshot/index.ts"
  - "rolling-context/index.ts"
  - "weekly-report/index.ts"
---

# Every function that calls an LLM, and the failure alert

## AI Architecture (canonical)

> The table of the three proxies (`.claude/rules/ai-proxy.md`, `media.md`, `weekly-report.md`) covers the CLIENT-FACING AI proxies only, NOT every function that calls an LLM (see the list
> below; it sets prompt-sanitiser and redeploy scope). `food-text-analysis`, `food-scan-analysis` and
> `cart-auditor` are NOT Edge Functions — they are `type` values POSTed to `ai-proxy`.

**Every function that calls an LLM (6).** Derived by grepping
`geminiChat|generateContent` across `supabase/functions/*/index.ts` — regenerate it that way
rather than editing by hand, because a hand-maintained list is what was wrong here twice:
- **Client-facing proxies (3, detailed in the table of `.claude/rules/ai-proxy.md`, `media.md` and `weekly-report.md`):** `ai-proxy`, `ai-media-proxy`,
  `weekly-report`.
- **Client-invoked, not proxies, but they DO call Gemini (2):**
  `assess-body-composition`, `daily-snapshot`. Both are
  `verify_jwt=true` and carry no cron-auth gate — they are not cron jobs.
- **Cron-dispatched and call Gemini (1):** `rolling-context`.

`weekly-recap-ready` is NOT among the 6 — it sends the "recap ready" push and calls no model. (History of
the former 15-function list and the `cron-ai-removal` batch:
`docs/superpowers/specs/2026-09-16-proactive-cron-ai-removal-design.md`.)

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `gemini_failure_alert` | `_shared/gemini_failure_alert.ts` `reportGeminiExhaustion(client, source, lastError, endpoint?)` on total Gemini exhaustion: `ai-proxy` (food_text_analysis, scan_meal, cart_auditor, prediction via `prediction_handler.ts`), `tool-loop.ts` hard-failure catch (chat), and `weekly-report` / `ai-media-proxy` / `assess-body-composition` / `daily-snapshot` / `rolling-context`. Inserts into `public.alerts` (trigger migration 133 → founder Telegram). `source` = `ai_proxy_gemini_exhausted` for live user-invoked sites (30-min dedup spans the app); cron `rolling-context` uses its OWN `rolling_context_gemini_exhausted`. Kill-switch `DISABLE_GEMINI_FAILURE_ALERT`. Server-side wiring has no mechanical gate (client side: `check_gemini_retry_and_telemetry_coverage.dart`). Modules that `serve(...)` at module scope are covered by source-grep tests; `daily-snapshot` has behavioral tests. Provenance: `docs/architecture/functions-detail.md`. | `alerts` table → Telegram, founder-only. |
