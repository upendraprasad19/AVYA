---
paths:
  - "providers/nutrition_provider.dart"
  - "services/custom_food_estimator.dart"
  - "services/food_text_usage_gate.dart"
  - "widgets/ai_breakdown_card.dart"
  - "widgets/cart_auditor_section.dart"
  - "widgets/food_logger_section.dart"
  - "widgets/log_food_modes/ai_mode_body.dart"
  - "widgets/log_food_modes/cart_mode_body.dart"
  - "widgets/log_food_modes/scan_mode_body.dart"
  - "widgets/scan_meal_section.dart"
---

# AI text, photo and cart: calls, caps, retries

## What lives here

- `food_logger_section.dart` — AI text analysis ("2 chapatis and dal") via `ai-proxy` with `type: 'food_text_analysis'` (gemini-3.1-flash-lite) → AI breakdown card. NOT a `food-text-analysis` Edge Function — no such function exists. **Mic (2026-11-14):** a `_MicTile` at the end of the field row (tap to start, the words form live in the field behind anything already typed; the field grows to 6 lines and each live write jumps it to its end, OI-348 Landing 3e `c7e3a2`; the tile is Stop, ANALYSE & LOG reads SEND, `LISTENING m:ss` + `CANCEL` under the field), on the same shared `SpeechInputService` as the coach. Messages (a refused microphone, no words heard, too short, the PRO daily cap) show INLINE under the field (`_notice`, key `speech_notice`), NEVER as a SnackBar: the Log sheet is a modal bottom sheet with no Scaffold, so a snackbar is drawn on the page behind it. A Stop commit puts the cursor back in the field, a hidden tab or a preemption does not (`speechEndWantsFocus`). The mic runs the SAME usage gate as ANALYSE before it listens (`_passesUsageGate`); a spoken meal is the existing `food_text_analysis` call, counted against its existing units (no new unit, no local parser).
- `scan_meal_section.dart` — photo capture → `ai-proxy` with `type: 'scan_meal'` (gemini-3.1-flash-lite vision, server ceiling COMBINED with cart_auditor: free 4/day, PRO 20/day since migration 153; the numbers the app and the coach state are per feature: scan 3 free / 10 PRO, cart 1 free / 10 PRO) → editable result via `_ScanResultEditor`.
- `cart_auditor_section.dart` — photograph a grocery cart or receipt → `ai-proxy` `type: 'cart_auditor'` → a health audit: a score ring (`health_score`), a green check or amber warning per item (`items[].verdict` `good` / `swap`) and swap lines (`swap_suggestions`). The reply shape is the server's (`cart_auditor_reply_shape`, `supabase/functions/.claude/rules/food.md`, OI-553); this reader is pinned against the server's fixture by `test/widgets/cart_auditor_reply_shape_test.dart`.

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `food_text_analysis` daily cap | server-side trigger `trg_food_text_rate_limit` (live definition migration 129) — 10/day free, 200/day PRO. Free arm lowered 50→10 in b8f4c2 to match `AppConstants.freeAiTextLogsPerDay`. Insert-first pattern: `ai-proxy` inserts placeholder row BEFORE Gemini. Two client call sites since step 6c: `AiBreakdownNotifier.analyse` (the AI tab and its mic, which feeds `analyse`) and the custom food sheet's "Estimate with AI" (`CustomFoodEstimator`). | client error mapping returns 429 → "limit reached". |
| `gateway_retry_cap` (OI-428, diagnose `5b1e0a`) | CLIENT: the four AI calls (food text in `AiBreakdownNotifier.analyse`, `ScanMealNotifier.scanImage`, `CartAuditorNotifier.analyseCart`, `CustomFoodEstimator`) each build ONE `GatewayRetryPlan.forTap()` per tap before the first send: `client_request_id` in the body on every send and `callFunction(maxColdStartRetries: 1)`, so a gateway 502/503/504 is re-sent ONCE after the last ladder wait (12 s) instead of three times; a failure the handler wrote itself (a Map body with a String `error`) is never re-sent while the cap is engaged (the old transient-500 recovery at these four sites is gone on purpose). A 409 `in_progress` / `refused` is an expected answer with its own copy (`requestReplayCopy`), never `recordNonFatal`. Local switch `disable_gateway_retry_cap` (configBox, default engaged). | `ai-proxy` `ai_request_replay` (`supabase/functions/.claude/rules/ai-proxy.md`): live only with `ENABLE_REQUEST_REPLAY` on; an app build without the id behaves as before. Tests `test/contracts/gateway_retry_cap_behavioral_test.dart`, `gateway_retry_cap_loopback_test.dart`, `custom_food_estimator_behavioral_test.dart`. |
| `ai_breakdown_notifier_save_meal` telemetry (APK +43 obs 1, diagnose `d8e2f4`, 2026-09-16) | `AiBreakdownNotifier.saveMeal` catch block (`nutrition_provider.dart`) now calls `ErrorTelemetry.recordNonFatal(reason: 'ai_breakdown_notifier_save_meal')` — was a bare `debugPrint`, invisible to `client_errors`. Root cause of the underlying founder-reported failure (breakfast/lunch/dinner saved, snack repeatedly didn't) was NOT conclusively identified — every throw site inside `NutritionWriteService.logMeal` is independently guarded with its own telemetry; this closes the one gap that had none. | `client_errors` table, `op_type = 'ai_breakdown_notifier_save_meal'`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Scan meal result not editable | `_ScanResultEditor` replaces the old read-only `_buildResult`. All scan results are mutable: editable meal name, per-item name/kcal/P/C/F/Fi, +Add Item, X Delete. Total recomputes on every keystroke via `onChanged: (_) => setState(...)`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Counters increment on save not API call | Pre-Test-#11: `UsageCounterService.increment(...)` was called from inside `NutritionWriteService.logMeal`. A free user analysing 50 AI-text meals without saving saw "50 remaining" while the server's `trg_food_text_rate_limit` Postgres trigger had counted every Edge Function call. Test #11 M1+M2: counters now increment at the API-call site (`food_logger_section._analyse`, `ScanMealNotifier.scanImage`, `cart_auditor_section.analyseCart`). Save sites no longer increment. Since the speech batch `_analyse` ticks ONLY for a call that SUCCEEDED (`analyseOutcome`): a failed call keeps the typed or spoken text for a one-tap retry and does not tick, because the server counts every call itself and its 429 is the authority (it also refunds a transport failure). A coach meal spends NO unit (OI-493: the coach's parse is not a `food_text_analysis` call, so the server never counted it). Cart auditor counter (previously dead code — no callsite passed `NutritionWriteSource.cart` to `logMeal`) is now wired. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |

## Tests pinning the rules here

- `test/contracts/food_text_analysis_daily_cap_test.dart`
- `test/contracts/ai_breakdown_notifier_save_meal_telemetry_test.dart` (behavioral — the catch block's `ErrorTelemetry.recordNonFatal` call, via fault-injection test seams)
