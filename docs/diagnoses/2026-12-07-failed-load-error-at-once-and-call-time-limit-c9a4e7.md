---
bug_id: c9a4e7
date: 2026-12-07
batch: oi-649-load-error-timeout
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  OI-649, found in the founder's web checks 2026-12-07: /admin opened by an account not on the admin list showed skeleton boxes for about 53 s before the clean
  "Not authorized" screen, although the server answered 403 within 0.2 to 1.5 s (the cloud log shows the SAME request sent 9 times in 37 s). A first attempt of
  the function hung 111 s and 150 s (then WORKER_RESOURCE_LIMIT 546) and the page stayed on skeletons throughout. Writer of the wait: Riverpod 3.2.1
  `ProviderContainer.defaultRetry` (`provider_container.dart:831`: up to 10 asks, 200 ms * 2^n capped at 6.4 s, 38.2 s in all, no stop for an Exception) picked by
  `element.dart:705` because no `retry:` was given at any of the three `ProviderScope` sites (`lib/main.dart:154`, `main_dev.dart:35`, `main_prod.dart:32`).
  Reader: `admin_dashboard_screen.dart:58` `.when(loading: ScreenLoadingSkeleton, error: _AdminErrorBody)`: a retrying provider is `AsyncLoading` with an error, so
  `.when` shows the skeleton for the whole ladder. Second writer of the wait: `SupabaseService._invokeRaw` (`supabase_service.dart:588`) had no per-attempt limit.
concept: >
  A screen that loads over a provider must reach its error state (and its retry button, root CLAUDE.md rule 13) at once for a final answer and within a stated bound
  otherwise; a cloud call must end. Stated once as a rule (`provider_retry.dart`: a final answer is never asked again, anything else at most twice) and once as a
  limit (`function_call_timeout.dart`: per attempt, explicit wins, a coach budget has none, any other call 120 s).
sot_registry_entry: provider_load_retry_rule
writers:
  - { file: lib/core/services/provider_retry.dart, method: "appProviderRetry / isFinalLoadError", line: 75 }
  - { file: lib/core/services/function_call_timeout.dart, method: "effectiveFunctionTimeout", line: 38 }
  - { file: lib/core/services/supabase_service.dart, method: "callFunction (the limit around the one raw invoke)", line: 567 }
readers:
  - { file: lib/main.dart, method_or_widget: "ProviderScope(retry: appProviderRetry)", line: 156 }
  - { file: lib/features/admin/screens/admin_dashboard_screen.dart, method_or_widget: "dataAsync.when", line: 58 }
hive_key_prefix: none
hive_key_formula: "none; two debug-set switches in configBox: disable_provider_retry_rule, disable_function_default_timeout"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/call_function_timeout_behavioral_test.dart
related_bugs: [c01d57, 5b1e0a]
recurrence: >
  Not a recurrence of a diagnosed bug. Sibling of the cold-start ladder `c01d57` (callFunction owns the re-send of a gateway answer) and of OI-428 `5b1e0a` (a capped
  re-send); the new rule leaves both untouched and makes a provider re-ask never multiply them (a FunctionException with a status is final for the provider).
ist_handling: not_applicable - no date key is read or written.
cross_account_guard: "not applicable: no per-user data is read or written; the admin call is still gated by the server (403)."
provider_invalidations: "None added. adminDashboardProvider still rebuilds on authUserIdTokenProvider; the screen's retry button still calls ref.invalidate."
telemetry_op_types: "None added. A TimeoutException surfaces to each caller's own catch."
forbidden_patterns_checked: >
  No key client-side; no migration; no live write; no new Edge Function call; no raw functions.invoke added (the one in _invokeRaw is unchanged and
  edge_function_503_retry_test passes); the callFunction doc comment has no word retry or 401 (retry_loop_guard_test passes); spendsQuotaPerCall stays inside the
  retryColdStart call (spends_quota_per_call_source_pins_test passes). Both switches read silently and an unreadable box means the rule is ON.
proposed_fix: >
  Plan `docs/plan-reviews/oi649-load-error-timeout.md` (two review rounds, no blocker; round 1 found the 90 s default would clip the weekly report and the status
  classification did not match the exception types, round 2 found the callers' catches were not all generic and the admin worst case). Rule: a final answer
  (Error, ProviderException, FinalLoadAnswer, TimeoutException, any FunctionException with a status, a 4xx AuthException, a request / schema / auth / data /
  integrity / privilege PostgrestException code) is never asked again; anything else at most twice (0.5 s, 1 s). Limit: callFunction(timeout:) per attempt;
  default 120 s only for a call with neither a timeout nor a coach budget; the admin call passes 20 s and maxColdStartRetries: 1; the weekly report passes its gate's
  120 s + 10 s; delete-account passes 150 s.
regression_test_planned: >
  test/contracts/provider_retry_rule_test.dart (the table), provider_retry_behavioral_test.dart (real container under fake time: a final answer ends at once with ONE run
  in 60 s, a socket failure runs exactly 3 times by 1.5 s, the counter-case without retry: runs 11 times), function_timeout_rule_test.dart,
  call_function_timeout_behavioral_test.dart (loopback: a server that never answers ends at the limit with one request; the admin 403 is one request; the admin cap is
  exactly two requests for a gateway answer and one for a handler-written one; the admin provider end to end reaches AdminNotAuthorizedException within 1 s and sends
  one request; a per-attempt case; a default-clips-plain-but-not-budget case), oi649_switches_real_config_box_test.dart (both switches on a real temp-dir configBox),
  gateway_retry_cap_loopback_test.dart (a timed-out AI food call shows the took-too-long copy, one send), provider_retry_wiring_pins_test.dart (presence only).
  MUTATION PROOF (self-attested; the runner is in the session scratchpad, not committed; match count asserted before every run, the file restored after): five mutants,
  all red: isFinalLoadError returns false (17 tests red), the invoke limit removed (2), a coach-budget call given the default (1), the admin cap removed (3), `retry:`
  dropped from lib/main.dart (1). After the B-pass: six more, all red: the limit moved around the whole loop, a budget call given the default, each switch getter flipped
  (`!= true` to `== true`), the defaultRetry delegation removed, the unreadable-box fallback flipped, the timeout branch of the food copy removed.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "provider_retry.dart, function_call_timeout.dart, supabase_service.dart, three main files, admin repository, reports and delete-account screens; flutter analyze --no-fatal-infos: no warning or error." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the loopback tests drive the real callFunction and the real admin repository against a server answering 403, 502 and nothing." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed or deployed." }
impact_analysis: >
  Stated limits. (1) The limit is PER ATTEMPT: a run of slow gateway answers still costs attempts x limit plus the backoff; the admin call is capped at one re-send, so its
  worst case is 52 s, and the observed hang ends at 20 s. (2) A call that timed out keeps running on the server; the client abandons it and never re-sends (a
  TimeoutException is not a FunctionException). (3) Callers that waited for ever now see a TimeoutException after 120 s; each caller's catch was read (plan section 4).
  (4) Direct client.functions.invoke sites and callFunctionAnonymous have no limit (filed as their own OI). (5) Reaches users with the next web deploy / APK; no device
  check is owed beyond opening /admin with a non-admin account and seeing "Not authorized" at once.
---

# A failed screen load shows its error at once; a cloud call ends (OI-649)

## Writer / reader map

See the front matter. Before: `ProviderScope` had no `retry:`, so the library's ten-ask ladder ran for every thrown Exception, and `callFunction` waited for as long as the
server did. After: one rule at the container (`appProviderRetry`) and one per-attempt limit around the one raw invoke.

## Audit of providers behind a loading branch (the OI asked for the list)

Every async provider in `lib/` is covered by the container rule: `adminDashboardProvider` (the defect), `referral_summary_provider` (its error branch hides the block),
`referral_eligibility_provider`, `promotion_history_provider` (local), `progress_photo_bytes` (a 4xx now ends at once), `preview_plan_provider` (local plan engine),
`authStateProvider` (a stream), and the Hive-first tab providers behind `HiveTabScaffold` (local; a throw is asked again at most twice instead of ten times). No provider
relied on the ten asks (none awaits a late Hive open).
