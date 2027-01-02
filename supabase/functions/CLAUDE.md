---
scope: edge_functions
parent: ../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-26
status: active
---

# Edge Functions — Local Rules

> This file is auto-loaded by Claude Code when working under `supabase/functions/`.
> Root CLAUDE.md (../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`supabase/functions/` holds every Deno Edge Function deployed to the
**fitness-app project (`dedsavbjuwgarrhphgnl`)**. They serve three roles:

1. **AI proxies** — the CLIENT-FACING AI calls, so API keys never live
   client-side. Exactly three: `ai-proxy`, `ai-media-proxy`, `weekly-report`.
   The food/scan/cart AI are `type` values on `ai-proxy`, not functions of their
   own — see the routing table in `.claude/rules/ai-proxy.md`.
   NOT the full set of LLM callers: `rolling-context` (cron) and two client-invoked
   non-proxy functions call Gemini too — **6 in total**; `.claude/rules/llm-callers.md`
   has the list (derive it by grep, never by hand).
2. **Payment / subscription** — `verify-payment`, `razorpay-webhook`,
   `validate-promo`, `redeem-referral`, `delete-account` (DPDP §17).
   `consume-day-swap` (day-swapper + sync-load batch) is quota-shaped like these
   but not payment — see `.claude/rules/day-swap.md`. `progress-review` (AS6c,
   no AI call) has its quota in its own table (`.claude/rules/weekly-report.md`).
3. **Cron-dispatched jobs** — FUNCTION slugs (three of these were previously
   listed under their pg_cron JOB name, which is a different string; the
   job → function mapping lives in `docs/operations/CRON_REGISTRY.md`):
   `morning-alert`, `pr-detection`, `streak-guardian`
   (job `streak-guardian-daily`), `rolling-context` (job
   `rolling-context-nightly`), `weekly-recap-ready`, `evaluate-rank-promotions`,
   `plateau-alert`, `protein-gap-alert`, `re-engagement`,
   `workout-window-closing`, `i-see-you-callout`, `clean-orphan-media`,
   `expiry-reminder`, `promote-community-item` (job
   `promote_community_item_daily`), `proactive-coach-promotion`,
   `founder-digest` (job `founder_digest_daily`, 08:00 IST — the founder's
   Telegram digest of yesterday's `usage_counters` + `alerts`; READ-ONLY, the
   one aggregate reader of the ledger, OI-153 2026-09-12).
4. **Trigger/webhook-dispatched, not cron:** `alert-critical-notify` — invoked ONLY by the
   `private.dispatch_critical_alert_notify()` trigger (migrations 133/134) via `pg_net.http_post` on a
   critical `alerts` INSERT; cron-secret authenticated via `_shared/cron_auth.ts`; telemetry in
   `cron_call_log` under `function_name = 'alert-critical-notify'`. `telegram-admin-bot` — founder's
   read-only admin console (`verify_jwt=false`, internet-facing; auth = Telegram webhook secret
   header + one allowlisted chat id, both checked in-handler). Reuses `_shared/founder_digest_content.ts`.
   Spec: `docs/superpowers/specs/2026-09-13-telegram-admin-bot-design.md`.

Shared helpers live under `_shared/`:

- `_shared/ist_date.ts` — IST date helpers (mirror of `lib/core/utils/ist_date.dart`).
- `_shared/cron_auth.ts` — service-role-key gate for every cron-dispatched function.
- `_shared/cron_telemetry.ts` — adoption-gated telemetry helper (test
  `cron_telemetry_adoption_test.dart` enforces every cron-dispatched function uses it).

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.
A `_test.ts` or a file under `testdata/` loads no topic: before changing one, open the code it tests.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/ai-proxy.md` | "`ai-proxy`"; `food_text_analysis`; `scan_meal`; `cart_auditor`; `ai_request_replay` (OI-428, diagnose `5b1e0a`); `ai_proxy_placeholder_resolution`; `food_text_analysis_daily_cap`; `chat_app_daily_cap`; `vision_analysis_daily_cap`; `coach_pending_guard` / `chat_turn_limit` (scale 2c, `d7c41e`); `text_the_database_takes` (server half, OI-751, `e7a4d1`); "food_text_analysis 429 when user is below daily cap"; in `ai-proxy`, `ai-proxy-pro` |
| `.claude/rules/llm-callers.md` | `gemini_failure_alert`; `free_ai_doors`; Every function that calls an LLM; Client-facing proxies; Client-invoked, not proxies, but they DO call Gemini; Cron-dispatched and call Gemini; in `ai-media-proxy`, `ai-proxy`, `assess-body-composition`, `daily-snapshot`, `rolling-context`, `weekly-report` |
| `.claude/rules/media.md` | "`ai-media-proxy`"; `media_free_image_lifetime_gate`; `pro_media_daily_caps`; `chat_media_signed_url`; `clean_orphan_media_pro_recheck`; in `ai-media-proxy`, `clean-orphan-media` |
| `.claude/rules/coach-tools.md` | `coach_card_outcome` (server half, OI-663, `6c3d9e`); `_shared/completion_tile_routing.ts`; `_shared/meal_ask.ts`; `_shared/tools/`; "A `null` the declaration allows is "not sent""; in `ai-proxy` |
| `.claude/rules/coach-prompt.md` | `diet_supplements_manual` (server half, Unit 4); `coach_server_text_snapshot_paths` (OI-538 Landing 3d-iii, `e2b7d4`); `coach_chat_reply_rules` (OI-538 Landing 3d-v, `c5e3a9`); `coach_write_claim_wording`; `coach_captains_log` (AS6a); `coach_open_suggestion` (AS6b-1); `coach_forget_rule` (OI-746); `coach_crisis_line` (OI-765); `coach_health_first` (OI-767); `coach_plan_change_claim` (OI-767); `coach_emergency_line` (OI-777); `_shared/water_sizes.ts`; in `ai-media-proxy`, `ai-proxy`, `proactive-coach-promotion`, `rolling-context`, `weekly-report` |
| `.claude/rules/coach-memory.md` | `coach_chat_archive` (AS6b-2a, `b2a7e4`); in `ai-proxy`, `rolling-context` |
| `.claude/rules/day-swap.md` | `day_swap_allowance` (server half); in `ai-proxy`, `consume-day-swap` |
| `.claude/rules/food.md` | `saved_food_resolution` (programme step 7, diagnose `e7b3d2`); `diet_preference_vocabulary` (server half, Unit 2b, `c9bc6a`); `diet_strategy_targets` (server half, Unit 3b-2); `cart_auditor_reply_shape` (OI-553, `e5e737`); `_shared/diet_filter.ts`; `_shared/serving_unit.ts`; `_shared/food_types.ts`; `_shared/diet_strategies.ts`; in `ai-proxy`, `daily-snapshot`, `get-community-review-items`, `promote-community-item`, `protein-gap-alert`, `weekly-report` |
| `.claude/rules/weekly-report.md` | "`weekly-report`"; `weekly_report_free_gate`; `server_progress_reviews` (AS6c, OI-300); `weekly_report_week_before` (AS6b-3, OI-754; `weekly-report/week_before.ts`, `own_lines.ts`); `hold_week_server_signal` (Unit 3D-a, OI-175 / FOB-4); in `progress-review`, `weekly-recap-ready`, `weekly-report` |
| `.claude/rules/payments.md` | `free_ai_window`; `create_order_rate_limit`; `promo_validate_rate_limit`; `promo_usable_rule`; `webhook_already_captured_recovery`; `verify_payment_rate_limit`; `verify_payment_verified_means_active_row`; `referral_reward_on_conversion`; `subscription_end_date_stacking`; `trial_purchase_door`; "**A payment-path log carries a whole error, Razorpay body, notes or raw client string** (a PostgREST `details` echoes the row, signature included)"; `_shared/promo_price.ts`; in `create-razorpay-order`, `razorpay-webhook`, `redeem-referral`, `restore-user-snapshot`, `validate-promo`, `verify-payment`, `verify-subscription` |
| `.claude/rules/account.md` | `delete_account_rate_limit`; `account_delete_refused` (OI-753, `c753b1`); `account_delete_billing` (`9be2d6`); `log_client_error_payload`; in `delete-account`, `log-client-error` |
| `.claude/rules/restore.md` | `restore_user_snapshot_paged_reads`; in `restore-user-snapshot` |
| `.claude/rules/push.md` | `partial_day_reminder_count`; `server_push_day_rules` (OI-538 Landing 4a, `85e99f`); `morning_alert_today_facts` (OI-538 Landing 4c, `4c7e1a`); `target_reached_server_port` (OI-638 unit 2, `a91d4f`); `server_plateau_notices` (OI-538 Landing 4d-iii, `4d3a1f`); `server_workout_reminder_sends` (AS7, OI-708); silent on a sick day (first month 3b); the free Sunday recap message (first month 5); the missed-workout question by message (first month 3e, `missed_workout_questions.told_at`); `_shared/days_until_expiry.ts`; `_shared/distinct_dates.ts`; `workout-window-closing`; Notification preferences; in `expiry-reminder`, `morning-alert`, `plateau-alert`, `proactive-coach-promotion`, `protein-gap-alert`, `streak-guardian`, `weekly-recap-ready`, `workout-window-closing` |
| `.claude/rules/rank-completion.md` | `server_schedule_completion` (OI-538 Landing 4c, `4c7e1a`); `server_rank_rules` (OI-538 Landing 4b-i, `4b1e7d`); in `evaluate-rank-promotions`, `future-prediction`, `proactive-coach-promotion`, `weekly-recalc` |
| `.claude/rules/exercise-rows.md` | `wle_live_summary_read_contract`; in `future-prediction`, `i-see-you-callout`, `pr-detection`, `weekly-recalc`, `weekly-report` |
| `.claude/rules/progress-ports.md` | `server_nutrition_on_target` (OI-538 Landing 4c, `4c7e1a`); `server_plateau_scan` (OI-538 Landing 4d-ii, `7b3e9d`); `server_pr_value` (OI-538 Landing 4e-i-a, `4e1a7c`); `weight_change_rule` (OI-538 Landing 4e-ii-a2-i); `server_adherence_rule` (OI-538 Landing 4e-ii-b, `4e2b7d`); `server_form_cues_rule` (OI-538 Landing 4e-iii, `4e3f1c`); in `future-prediction`, `i-see-you-callout`, `morning-alert`, `pr-detection`, `protein-gap-alert`, `weekly-report` |

## Deploy protocol

Two deploy paths exist; both must produce **byte-identical output to git**.

### Preferred: host-shell deploy (any function with nested `_shared/tools/` or payload >100KB)

```bash
cd "C:/Upendra/Claude Code/Fitness App"
node .claude/emit_payload.js <fn> --auto --functions-dir <worktree>/supabase/functions
node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl <fn> .claude/_payload_<fn>.json <verify_jwt>
```

- **Token:** `<primary repo>/.supabase/supabase access token.txt` WORKS and is what `.claude/token_path.js` resolves (from any worktree). `supabase/.supabase/supabase access token.txt` on the VPS holds a REVOKED token (HTTP 401, verified 2026-10-02): do not use it there (Windows clone unverified). Both gitignored.
- **Byte-identical:** no MCP path-mangling. First used Phase C.5 → `ai-proxy` v43.
- **Path scheme:** all `_shared/` imports MUST use `from "../_shared/..."` (parent dir).
  The legacy MCP `deploy_edge_function` tool silently mangled `./_shared/` imports.

### Legacy: MCP `deploy_edge_function`

Still works for small **single-file** functions. Do NOT use for `ai-proxy`
(nested `_shared/tools/`) or anything >100KB. The `supabase` CLI is logged into
the **wrong account** (Upendra's personal, not the fitness app) — never use it.

After every deploy, run a smoke test via the `/edge-function-deploy-rollback`
skill (HTTP 200 + expected response shape) and record the resulting version in
the diagnose-doc + project retrospective.

**Boot-verification caveat (diagnose f5d8c3):** for a `verify_jwt=true` function the unauthenticated
smoke gets a **401 from the GATEWAY before the module loads** — it does NOT confirm boot. Boot-verify
with an anon-key Bearer: `curl -X POST <url> -H "Authorization: Bearer <SUPABASE_ANON_KEY>"` → **503 =
boot-broken**, the module's own 4xx = booted (deploy-skill bug-class 6.5). Removed `{ encode }` imports from
`deno.land/std@>=0.210/encoding/(hex|base64)` boot-fail on the NEXT redeploy — gate
`scripts/check_std_encoding_import_rot.dart` blocks it (bug-class 6.6).

## Who is PRO, and until when

**No `users.subscription_status` / `subscription_expires_at` (OI-202, migration 152).** Those mirror columns, `trg_subscription_update_user`, `update_user_subscription_status()` and `extend_subscription()` are dropped; PRO is `fetchProUserIds` / `isProUser` and any per-user expiry question is `fetchLatestActiveEndByUser` + the pure reducers, all in `_shared/subscription.ts`. A failed read returns `null` (NOT an empty map — that would print "nobody is expiring"). Deploy order when the columns are dropped: Edge Functions FIRST (razorpay-webhook 500s when its `users.update` fails). Scan: `test/contracts/subscription_columns_dropped_test.dart`.

## AI Architecture (canonical)

Every AI proxy enforces input limits server-side: **message ≤ 5K chars**,
**snapshot ≤ 10K chars** (CLAUDE.md §4.4 rule 18). Every catch block returns
`{error: "Internal server error", request_id: <8-char hex>}` and logs
`console.error("[fn-name] request_id=X", err)` — never `JSON.stringify(err)`
into the response body (CLAUDE.md §4.4 rule 17).

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| Cron auth gate | `_shared/cron_auth.ts` (service-role-key + JWT decode fallback) | every cron-dispatched function. Adoption gated by `cron_auth_adoption_test.dart`. |
| Cron telemetry | `_shared/cron_telemetry.ts` | every cron-dispatched function. Adoption gated by `cron_telemetry_adoption_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| **A `_shared/` change breaks a test in a function folder you never opened** | CI runs `deno test --no-check --allow-all supabase/functions/` over the WHOLE tree, not per-function. Before pushing any `_shared/` change run that exact command locally with `--node-modules-dir=none` (~21 s / 739 tests measured). | PR #47, `bd6e5b1f` (`telegram-admin-bot/index_test.ts` fake lacked `.in()`) |
| **Deploying from a feature branch that is behind `main` rolls back main's live code** | A deploy uploads the WHOLE bundle from the local tree. Before any non-`main` deploy: `git fetch origin main` then `git diff --name-only HEAD...origin/main -- supabase/functions`; non-empty and touching the function or an imported `_shared` file ⇒ merge `origin/main`, `deno check`, then deploy. | 2026-09-28 near-miss (merge `19b42747`) |
| API key in client | ALL AI calls through Edge Functions. Never expose API keys client-side. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Promo code enumeration | `validate-promo` requires JWT auth. Never expose promo discount_pct to unauthenticated callers. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Edge Function leaks stack trace | Every catch block MUST return `{error: "Internal server error", request_id: <8-char hex>}` and log `console.error("[fn-name] request_id=X", err)` server-side. Never `JSON.stringify(err)` into the response body. Validation errors (400s) are the only exception — they ARE user-actionable and safe to return verbatim. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Cron jobs send `Authorization: Bearer null` → 401 every tick | Vault `service_role_key` must be populated; resolve via `private.morning_alert_get_service_key()`, never hardcode the anon JWT. pg_cron reports "succeeded" for `net.http_post()` regardless of HTTP status. Closed 2026-05-12. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| `pr-detection` cron loops 401 despite the Vault fix | The in-function gate compares `token === Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")`; the Vault JWT drifted from the env key. Founder-only fix: re-copy the service_role JWT into Vault. Affects every C-4-gated cron function. Diagnose 5a65bd. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| `client.functions.invoke()` 409 inside try is dead code | `supabase_flutter ^2.12.0` THROWS `FunctionException` on any non-2xx. `if (resp.status == 409)` inside `try` never executes. Detect via `catch (e) { if (e is FunctionException && e.status == 409) ... }`. APK Test #12.5 root cause. | `feedback_function_exception_class.md` |
| Used `supabase` CLI to set a secret | CLI is logged into Upendra's personal account, NOT the fitness app account. Use MCP tools or the Supabase Dashboard logged in as `myfitnessjourney1988@gmail.com`. Root CLAUDE.md §2a. | Root CLAUDE.md §2a |
| **Local `deno check` / `deno test` silently rewrites the tracked `node_modules/`** | Always pass **`--node-modules-dir=none`** (`deno check --node-modules-dir=none supabase/functions/<fn>/index.ts`; `deno test --no-check --allow-all --node-modules-dir=none supabase/functions/<fn>/`). Recovery: `rm -f node_modules/pg && rm -rf node_modules/.deno && git checkout -- node_modules/`. Keep module scope side-effect-free (`if (import.meta.main) serve(handler)`); a module reading `SUPABASE_URL` at import needs `Deno.env.set(...)` BEFORE a dynamic `await import("./index.ts")`. | OI-153 (2026-09-12) |
| **A helper's fail-safe direction belongs to the CALLER (`isProUser` is false on error)** | Right for notification copy, WRONG in front of a delete: a destructive caller uses `readProState` (`pro`/`free`/`unknown`) and acts only on `free`. A user can hold several unexpired active rows (a renewal), so a user-keyed `subscriptions` read ending in `.maybeSingle()`/`.single()` needs `.limit(1)` (plus `.order(...)` when the row's own value is used); a derived sweep pins `.limit(1)`. Detail: `docs/architecture/functions-detail.md`. | OI-321, f2b9d4 |
| **A Telegram fetch error's `.message` carries the bot token** | Never log/store `err` or `err.message` from a Telegram fetch; surface `err.name` only (`founder-digest`'s `telegramErrorSummary`). | OI-153 (2026-09-12) |

## Tests pinning the rules here

- `test/contracts/`: `ai_proxy_placeholder_resolution_test`, `ai_proxy_day_injection_test`, `ai_media_proxy_{ssrf_allowlist,user_scope,status_code_classification,telemetry}_test`, `media_free_image_lifetime_gate_writer_to_reader_test`, `pro_media_daily_caps_writer_to_reader_test`, `coach_replies_test` (server-client copy mirror), `delete_account_rate_limit_writer_to_reader_test`, `verify_payment_rate_limit_writer_to_reader_test`, `verify_payment_verified_means_active_row_writer_to_reader_test`, `cron_auth_adoption_test`, `cron_telemetry_adoption_test`, `food_text_analysis_daily_cap_test`, `vision_analysis_daily_cap_test` (pins the words `COMBINED with` and `free 4/day, PRO 20/day` of the `scan_meal`/`cart_auditor` rows in `.claude/rules/ai-proxy.md`), `edge_function_{safety,503_retry,cold_start_retry_behavioral,storage_race_retry}_test`, `spends_quota_per_call_source_pins_test`, `call_function_spends_quota_per_call_behavioral_test`, `error_telemetry_payload_contract_test`, `chat_media_signed_url_test`.
- Deno: `supabase/functions/ai-media-proxy/index_test.ts` (user-scope guard over the RESOLVED URL, behavioural); `supabase/functions/redeem-referral/index_test.ts` (the paid-referee guard of migration 159, fake client; importing `index.ts` must bind no server: `serve()` sits under `if (import.meta.main)`).

## See also

- `supabase/migrations/CLAUDE.md` — migration header convention + backups manifest pairing.
- `docs/architecture/functions-detail.md` — moved-out history, provenance and correction notes for this file.
- `docs/architecture/ai.md` — model matrix + tool dispatcher + semantic retrieval.
- `docs/architecture/payment.md` — Razorpay flow + DPDP delete-account.
- `.claude/skills/edge-function-deploy-rollback/SKILL.md` — emit-payload → byte-identical-deploy → smoke flow.
- Root CLAUDE.md §0 (deploy commands) + §2a (account identity) + §4.4 (rules 16-19).
