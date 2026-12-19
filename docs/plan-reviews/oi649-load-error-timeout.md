---
branch: oi649-load-error-timeout
plan: docs/plan-reviews/oi649-load-error-timeout.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi649-load-error-timeout-bpass.md
---

# Plan: OI-649 — a failed screen load shows its error at once; cloud calls get a time limit

- **Execution mode (decided at start, §4.12.7):** INLINE in this worktree. The reviews and the B-pass are context-blind subagents; the code is one writer.
- **Tier:** treated as L (round-1 finding 5): `callFunction` is the one path for payment, AI, sync and auth calls, so the full pipeline, a kill switch for each half (flag protocol §4.6) and the B-pass apply. Blast radius `account` (`scripts/blast_radius_from_diff.dart`).

## 1. Ground truth (writers and readers by file:line)

**Part A: the retry ladder.**

- Retry owner: `riverpod-3.2.1/lib/src/core/provider_container.dart:831` `ProviderContainer.defaultRetry`: up to 10 retries, delay `200 ms * 2^n` capped at 6.4 s (sum 38.2 s), and NO retry only for `ProviderException` or `Error`. `element.dart:705` picks `origin.retry ?? container.retry ?? defaultRetry`. A thrown `Exception` (our `AdminNotAuthorizedException`, `FunctionException`, `TimeoutException`) is therefore retried 10 times. Matches the cloud log (9 sends in 37 s).
- No override exists: `grep -rn "retry:" lib` finds only comments; the three `ProviderScope(` sites are `lib/main.dart:154`, `lib/main_dev.dart:35`, `lib/main_prod.dart:32`, none passes `retry:`. `flutter_riverpod` `ProviderScope` has the `retry` parameter (`provider_scope.dart:79`, forwarded at `:165`).
- Writer of the final answer: `lib/features/admin/repositories/admin_dashboard_repository.dart:30-32` throws `AdminNotAuthorizedException` on a `FunctionException` 403. Provider: `lib/features/admin/providers/admin_dashboard_provider.dart:12-15`.
- Reader that waits: `lib/features/admin/screens/admin_dashboard_screen.dart:58` `dataAsync.when(loading: ScreenLoadingSkeleton, error: _AdminErrorBody)`. `AsyncValue` stays `AsyncLoading` (with the previous error as `error`, not shown by `.when`) while a retry is pending, so the error body waits for the ladder.

**Part B: no time limit.** `lib/core/services/supabase_service.dart:588-593` `_invokeRaw` is the one raw invoke; `callFunction` (`:504-570`) wraps it in `retryColdStart` with no per-attempt limit (only `refreshTimeout` on the token refresh, `:428`, and the coach `CoachCallBudget`, which is checked between attempts, `coach_call_budget.dart`). A hung function (observed 111 s and 150 s then 546) leaves the caller awaiting.

**Audit of providers behind a skeleton or loading branch (the OI asks for the list):**

| Screen / widget | Provider | Source | Result |
|---|---|---|---|
| Admin dashboard | `adminDashboardProvider` | Edge Function | the defect; fixed by A + B |
| Referrer counters (`referrer_counters_block.dart:25`) | `referrerSummaryProvider` | RPC | error branch is `SizedBox.shrink()`; the rule shortens its skeleton only |
| Home, Nutrition, Train, Profile (`HiveTabScaffold`, skeleton while the Hive session opens) | Hive-first providers | local | not network; a throw there is a local fault, retried at most twice under the rule |
| Rank record sheet, Preview workout, Reports (`reports_screen.dart:165` calls `callFunction` directly, not a provider) | local / direct | local / direct | Reports gets the time limit of Part B only |

## 2. The rule (stated once)

New file `lib/core/services/provider_retry.dart` (next to the services, not a new directory; imports `package:flutter_riverpod/misc.dart show ProviderException`; the function is typed `Duration? Function(int, Object)`, which `ProviderScope.retry` accepts, so the `Retry` typedef, an internal export, is not needed):

- `abstract interface class FinalLoadAnswer {}`: an exception that is a final answer, never worth a re-ask. `AdminNotAuthorizedException implements FinalLoadAnswer`.
- `bool isFinalLoadError(Object e)`, classification by TYPE, never by text:
  - `Error`, `ProviderException`, `FinalLoadAnswer`, `TimeoutException` -> final (a hang is already a full time limit; asking again multiplies it).
  - `FunctionException`: any `status` other than 0 -> final (a real HTTP answer: `callFunction` already owns the re-send of 502/503/504 and spent its ladder, so a provider re-ask would multiply it: round 2 finding 2); status 0 (`FunctionsFetchException`, no answer at all, which `callFunction` does not re-send) -> retryable.
  - `AuthException`: `statusCode` is a `String?`, parsed with `int.tryParse`, the same 400..499 rule; unparseable -> retryable.
  - `PostgrestException` has no HTTP status field; its `code` (a `String?`) is final when it matches `^(PGRST[123]\d\d|4(?!08)\d\d|22...|23...|42...)$` (PGRST1xx request, PGRST2xx schema and PGRST3xx auth families, a 4xx kept by the `fromJson` fallback, SQLSTATE classes 22 data, 23 integrity, 42 privilege/syntax, five characters), else retryable.
  - Everything else (socket, TLS, an unknown `Exception`) -> retryable.
- `Duration? appProviderRetry(int retryCount, Object error)`: with the kill switch engaged, `ProviderContainer.defaultRetry(retryCount, error)` (the library rule, verbatim); else `null` when `isFinalLoadError` or after 2 retries, else `500 ms * 2^retryCount` (0.5 s, 1 s). Switch `configBox['disable_provider_retry_rule']`, read silently, unreadable = rule ON, same shape as `SyncFlags.customFoodLockEnabled`.
- Wired at the three `ProviderScope(retry: appProviderRetry, ...)` sites (a top-level function tear-off is const).

Why 2 retries and not 0: a flaky first call on mobile data (`SocketException`, a 503 during a cold start) usually passes at the second try. Why not 10: nothing observed needs it (round 1 found no provider that relies on the ladder: none awaits a late Hive open), and each retry delays the retry button.

**Time limit (a PER-ATTEMPT limit; the plan no longer calls it overall).** `callFunction(..., Duration? timeout)`:

- A pure `Duration? effectiveFunctionTimeout(Duration? timeout, CoachCallBudget? budget, {bool defaultEnabled = true})`: an explicit `timeout` always wins; else a call with a `budget` gets NONE (the budget owns its limits: 75 s chat, 120 s photo, 90 s turn); else `SupabaseService.defaultFunctionTimeout` = 120 s (the longest limit any existing no-budget caller already chose: the weekly report's 120 s, `weekly_report_refresh_policy.dart:48`; a Supabase function dies at 150 s); the default alone is switched off by `configBox['disable_function_default_timeout']` (unreadable = ON). An explicit timeout is not behind the switch.
- Applied around the one raw invoke: the closure handed to `retryColdStart` becomes `() => _invokeRaw(...).timeout(limit)` (the literal `client.functions.invoke(` stays only inside `_invokeRaw`, so `edge_function_503_retry_test.dart` and `retry_loop_guard_test.dart` still hold; the callFunction doc comment must not contain "retry" or "401"). `spendsQuotaPerCall:` stays inside the `retryColdStart(...)` call (`spends_quota_per_call_source_pins_test.dart`).
- A `TimeoutException` is not a `FunctionException`, so `retryColdStart` (`:661`) rethrows it at once: no re-send of a request whose handler may still run. The abandoned call keeps running on the server.
- Worst case, stated: a limit per attempt, so a call answered with repeated 502/503/504 still costs attempts x limit plus the 20 s backoff. The admin call therefore passes `timeout: 20 s` AND `maxColdStartRetries: 1` (a read: nothing to spend): worst case 2 x 20 s + 12 s = 52 s of repeated gateway answers, 20 s for the observed hang. Because `appProviderRetry` treats every HTTP answer as final, the SCREEN's worst case is the same 52 s (a provider re-ask would have tripled it: round 2 finding 2).
- Explicit limits at the two callers the default would otherwise judge: the weekly report `reports_screen.dart:165` passes `timeout: WeeklyReportCallGate.callTimeout + 10 s` (its own outer `.timeout(callTimeout)` fires first and stays the one that decides; the stale comment at `weekly_report_refresh_policy.dart:45-47`, "callFunction has no timeout of its own", is rewritten in the same commit); `delete_account_screen.dart:85` passes `timeout: 150 s` (an account cascade; a client limit under the server's finish would report failure for a deletion that succeeded).

**Every no-budget caller of `callFunction` outside `supabase_service.dart` (26 sites) and its limit under this plan:** `ai_service.predict` (:454) default 120 s; `nutrition_provider.dart` (3 AI calls) default; `razorpay_service.dart` (3; verify-payment already wrapped in `kPhase2CallTimeout` 60 s) default; `error_telemetry.dart` (2, fire-and-forget) default; `paywall_sheet.dart`, `user_repository.dart`, `referral_repository.dart` (redeem), `onboarding_provider.dart` (redeem), `custom_food_estimator.dart`, `day_swap_allowance.dart`, `subscription_service.dart`, `play_billing_service.dart` (`revenuecat-sync`, `spendsQuotaPerCall`), `sync_service.dart` (daily-snapshot, `restore-user-snapshot`; its own `restoreOpTimeout` 45 s wraps the restore) default; `submissions_repository.dart` (2 `get-community-review-items`) default; `reports_screen.dart` explicit; `delete_account_screen.dart` explicit; `admin_dashboard_repository.dart` explicit 20 s. Coach-budget callers (`ai_service` chat :385, media :735) get no default.

## 2b. Audit of providers (every async provider in `lib/`, retry applies to each)

`adminDashboardProvider` (the defect; fixed), `referral_summary_provider.dart:53` (RPC; its error branch hides the block, the rule only shortens its skeleton), `referral_eligibility_provider.dart:27`, `promotion_history_provider.dart:35` (local), `progress_photo_bytes.dart:162` (storage read, `FinalLoadAnswer`-class 4xx now ends at once), `preview_plan_provider.dart:45` (local plan engine), `authStateProvider` (a `StreamProvider`, `auth_provider.dart:84`), and the Hive-first tab providers behind `HiveTabScaffold` (local; a throw there is a local fault, at most two retries instead of ten). Screens that show a skeleton over them: admin, referrer counters, Home/Nutrition/Train/Profile first frames, rank record sheet, preview workout; Reports calls `callFunction` directly (time limit only).

## 3. Tests (fail without the fix)

1. `test/contracts/provider_retry_rule_test.dart` (pure): a table: `Error`, `TimeoutException`, `AdminNotAuthorizedException`, `FunctionException` 400/401/403/404/408/429/500/502 -> null; status 0 -> 0.5 s then 1 s then null; `AuthException` with statusCode '401' final, '503' and 'abc' retryable; `PostgrestException` `PGRST301`, `42501`, `23505` final, `PGRST002`, null code retryable; `SocketException` retryable; retry 2 -> null; switch engaged -> the library's own answers (10 retries, 6.4 s cap).
2. `test/contracts/provider_retry_behavioral_test.dart` (fakeAsync, real `ProviderContainer(retry: appProviderRetry)`): a provider throwing `AdminNotAuthorizedException` is `AsyncLoading`/retrying at t=0, `AsyncError` after the first microtask flush, and its body ran ONCE after 60 s of fake time. A provider throwing `SocketException` runs exactly 3 times by 1.5 s and ends in `AsyncError`. Counter-case: a container WITHOUT `retry` runs 11 times by 40 s. Assert on `.hasError` and `.retrying` explicitly (a retrying provider reads `isLoading && hasError`).
3. Source pin (presence only): each of `main.dart`, `main_dev.dart`, `main_prod.dart` passes `retry: appProviderRetry` (`grep -c`); `admin_dashboard_repository.dart` passes `timeout:` and `maxColdStartRetries: 1`; `reports_screen.dart` and `delete_account_screen.dart` pass `timeout:`.
4. `test/contracts/function_timeout_rule_test.dart` (pure): `effectiveFunctionTimeout`: explicit wins; a budget with no timeout -> null; neither -> 120 s; the switch off -> null for the default only, an explicit one still returned.
5. `test/contracts/call_function_timeout_behavioral_test.dart` (loopback server as in `call_function_spends_quota_per_call_behavioral_test.dart`; each case wrapped in an outer `.timeout(10 s)` so a mutant FAILS instead of hanging): a server that never answers makes `callFunction('x', timeout: 300 ms)` throw `TimeoutException` after about 300 ms with ONE request seen at the server and no re-send; a server answering 403 makes `AdminDashboardRepository.fetch()` throw `AdminNotAuthorizedException` with ONE request; a server answering 502 with a non-Map body makes `callFunction('admin-dashboard-data', timeout: 2 s, maxColdStartRetries: 1)` see exactly TWO requests (short `coldStartBackoffsOverrideForTest`), and one answering 502 with `{"error":"x"}` see ONE (the handler-answered rule): the behavioural proof of the admin cap, not a grep.
6. End to end: `adminDashboardProvider` on a real `ProviderContainer(retry: appProviderRetry, overrides: [authUserIdTokenProvider.overrideWithValue('u')])` (the existing pattern, e.g. `test/contracts/past_week_scale_guard_test.dart:143`) against the 403 loopback server: `AsyncError(AdminNotAuthorizedException)` within 1 s of real time and ONE request.

**Mutations (rule 21):** (a) make `isFinalLoadError` return false -> tests 1, 2, 6 redden; (b) remove `.timeout(limit)` from the invoke closure -> test 5 reddens (outer guard); (c) drop `retry:` from one `main_*.dart` -> test 3 reddens; (d) make `effectiveFunctionTimeout` return the default for a budget call or null for neither -> test 4 reddens; (e) remove `maxColdStartRetries: 1` -> the two-request case of test 5 reddens (the source pin in test 3 is presence only).

## 4. Out of scope and decisions

- No migration, no Edge Function, no deploy. Client only; reaches users with the next APK / web deploy.
- Switches (flag protocol): `disable_provider_retry_rule`, `disable_function_default_timeout` (configBox, silent read, unreadable = ON, debug-set only; removal tracked as one OI minted with `scripts/mint_oi.sh` at the end of this unit). The old paths are the library default retry and no limit; both stay reachable.
- Callers that previously waited indefinitely now see a `TimeoutException`. The catches, read one by one (round 2 finding 1): `user_repository.dart:1498` `assessBodyComposition` catches `FunctionException` only and rethrows; its one caller `edit_profile_screen.dart:1932` sits in a function whose outer `catch (e, st)` shows "Assessment failed. Please try again." and runs `finally`; `subscription_service.dart:1058` `verifyFromServer` ends in `on Exception catch` returning the local PRO state (a `TimeoutException` is an `Exception`); `day_swap_allowance.dart:120` is inside `_consume`'s `catch (e, st)`; `referral_repository.dart:167` has a generic `catch`; `sync_service.dart` :2676 and :2700 generic; the remaining callers (nutrition provider, paywall, submissions, onboarding redeem, razorpay, play billing, custom food estimator, ai_service predict) are read by the B-pass with this list as its brief.
- Out of scope, stated so the OI is not read as closed for them: the direct `client.functions.invoke(` sites with no limit (`sync_service.dart:1117`, `:1476`, `:3221`, `:3315`, `video_render_provider.dart:67`, `:109`) and `callFunctionAnonymous` (the pre-auth telemetry lane). They are filed as ONE new OI (`mint_oi.sh`) at the end of this unit.
- Process items owed by the commit: a diagnose-doc (`closes-diagnose:` + `closes-oi: OI-649`, `touched_layers_checked`), a row in `lib/core/services/CLAUDE.md`, a note in `lib/features/admin/CLAUDE.md`, the SoT registry entries, `docs/naming_conventions.md`.
- SoT registry: new concept `provider_load_retry_rule` (writer `provider_retry.dart`, readers the three `ProviderScope` sites) and `edge_function_call_time_limit` (writer `supabase_service.dart` `callFunction`, readers the 26 callers). Naming (§4.7): append `FinalLoadAnswer`, `appProviderRetry`, `effectiveFunctionTimeout`, `defaultFunctionTimeout` to `docs/naming_conventions.md`.
- Round 1 disposition: findings 1, 2, 3, 4, 5, 7 folded above (finding 1 by an explicit limit at the two callers plus a 120 s default; 4 by stating per-attempt and capping the admin call); 6 and 8 honoured in the design; 9 and 10 confirm the audit.
