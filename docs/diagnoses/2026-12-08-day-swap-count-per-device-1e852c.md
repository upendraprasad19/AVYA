---
bug_id: 1e852c
date: 2026-12-08
batch: oi287-swap-allowance-read (founder web observations 2026-12-08, obs 1)
status: fixed
blast_radius: platform
symptom: >-
  On the founder's PRO account, two day swaps were made this week, but the Train tab showed "3 swaps left this week." Live: usage_counters day_swap for the
  week of Mon 7 Dec held used = 2 (updated 2026-12-08 12:06 UTC); the device's local copy held nothing for that week.
concept: day_swap_allowance
sot_registry_entry: day_swap_allowance (writer refreshFromServer added); usage_quota_ledger (read mode reader added)
writers:
  - { file: lib/core/services/day_swap/day_swap_allowance.dart, method: "recordSwap (+1 on the phone) and _consume (the device's OWN consume reply): the only writers before this fix", line: 71 }
  - { file: lib/core/services/day_swap/day_swap_allowance.dart, method: "refreshFromServer / _readAndApply (NEW: the account's counts from the read mode)", line: 186 }
  - { file: supabase/functions/consume-day-swap/index.ts, method: "serve handler: consume_quota('day_swap') on every swap (server count); read branch added", line: 112 }
readers:
  - { file: lib/core/services/day_swap/day_swap_allowance.dart, method_or_widget: "DaySwapAllowance.current (reads only userBox['day_swap_allowance'])", line: 54 }
  - { file: lib/features/train/providers/day_swap_provider.dart, method_or_widget: "daySwapAllowanceProvider (follows revision)", line: 123 }
  - { file: lib/core/services/swap_service.dart, method_or_widget: "preview / swapDays spent check", line: 579 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getSwapsLeftForLookahead (coach swaps_left)", line: 1445 }
hive_key_prefix: day_swap_allowance
hive_key_formula: "userBox['day_swap_allowance'] = { '<IST Monday>': {used, limit?, pro?, server_seen_at_ms?} }"
sync_methods: [none: the count is not a synced row; the server's ledger is usage_counters, written only by consume_quota]
restore_methods: [SyncService._restoreIfNeeded (finally: refresh, forced), SyncService.restoreFromCloudForUser (finally: refresh, forced), SyncService._onAppResumed (refresh, 2-minute throttle)]
cloud_table: usage_counters
cloud_columns: [user_id, quota_key, window_start, used]
contract_test_path: test/contracts/day_swap_allowance_writer_to_reader_test.dart
ist_handling:
  - { file: supabase/functions/consume-day-swap/read_mode.ts, line: 41, fn: "currentWeekWindowIso (IST Monday 00:00 as a UTC instant for the filter)" }
  - { file: supabase/functions/consume-day-swap/read_mode.ts, line: 76, fn: "mapReadRows (row instant -> IST Monday date, istDateStr)" }
  - { file: lib/core/services/day_swap/day_swap_allowance.dart, line: 230, fn: "_readAndApply (current IST Monday via DaySwapRules.mondayOf(istTodayStr()))" }
provider_invalidations: "None added: daySwapAllowanceProvider already listens to DaySwapAllowance.revision, which the refresh bumps once per write (never for an answer that changes nothing)."
telemetry_op_types:
  success: []
  failure: [day_swap_allowance_refresh, sync_service_day_swap_allowance_refresh]
cross_account_guard: "true: the refresh captures the open userBox and the owner id before the call and writes only if the box is still open AND the owner is unchanged (the OI-526 wipe clears the owner first, closeAll closes the box first; a test lands the answer in each window)."
forbidden_patterns_checked:
  - { pattern: "consume_quota", absent: true, scope: "supabase/functions/consume-day-swap/read_mode.ts and the read branch of index.ts" }
  - { pattern: "refreshFromServer\\(", absent: true, scope: "every lib/ file except day_swap_allowance.dart and sync_service.dart (no widget or provider trigger)" }
proposed_fix: >-
  The phone copy was per device and was corrected only by that device's own swap replies; a sign-out wipes it. The founder chose (chat, 2026-12-08) to fetch the
  count in the restore. consume-day-swap gains a read mode (`{mode: "read"}`, no week_start: the deployed function answers 400 and spends nothing, so any rollout
  order is safe) in its own file read_mode.ts, returning `{limit, pro, weeks}` for the caller's own rows from the current IST week on, used RAW. The consume reply
  gains `pro` (replyWithTier) so both replies stamp the tier the limit belongs to. DaySwapAllowance.refreshFromServer makes the reply the phone copy (server wins
  both ways; an unlisted stored week reads 0), behind kill switch disable_day_swap_allowance_read, triggered from both restores (finally, forced) and resume
  (throttled). Plan docs/plan-reviews/oi287-swap-allowance-read.md, four review rounds.
regression_test_planned:
  - test/contracts/day_swap_allowance_writer_to_reader_test.dart (group refreshFromServer, 21 tests: the founder's case, both directions, races, throttle, tier stamp x4, guards)
  - test/sync/day_swap_allowance_restore_triggers_test.dart (the real launch, sign-in and resume entry points over the stub server)
  - test/contracts/day_swap_allowance_read_wiring_test.dart (presence: the handler branch order, scope, the finally placements)
  - supabase/functions/consume-day-swap/read_mode_test.ts (behavioural, a recording fake client)
  MUTATION PROOF (self-attested; runner in the session scratchpad, match count asserted before each run, file restored after): client 24 mutants (C1-C24: every guard, the
  throttle, the clock-back rule, the unlisted-week rule, the no-op write skip, the tier stamp in both writers, the 400 silence, the in-flight release, the three triggers,
  the meal pull kept on resume), all reddened; C6 (box guard) and C13 (stamp a constant tier) first SURVIVED and got the closeAll-window test and a stamp assertion.
  Server 9 mutants (D1-D9: no user filter, no key filter, a cap, a non-Monday row, an error read as empty, a loose mode check, the tier flipped, a +05:30 filter,
  a negative count), all reddened.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "files above; flutter analyze --no-fatal-infos clean of warnings and errors." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the contract test reads and writes the real userBox key, through real session close and wipe." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-08: usage_counters day_swap row for the founder, window_start 2026-12-06 18:30+00, used 2." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "consume-day-swap source changed (read_mode.ts, index.ts); the deploy waits for the founder's go. Until then the app's read gets 400 and changes nothing (silent)." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "usage_counters has RLS on and no policy (migration 128): the read stays server-side on the service-role client, scoped by .eq(user_id) from the verified token." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "request {mode:'read'} / reply {limit, pro, weeks}; consume reply + pro; both pinned on each side." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - a6d2f9  # OI-414: consume-day-swap is sent once; the under-count direction this read now settles at the next launch
  - c4055a  # the allowance provider rebuilds on an account switch: the cross-account guard class
recurrence: >
  Not a recurrence of a diagnosed bug. OI-287 (filed 2026-10-03) recorded this exact gap as accepted per-device behaviour, blocked on a read path; the founder chose the path today.
impact_analysis: >-
  Every signed-in launch, sign-in and resume sends one read (resume at most every 2 minutes). Server wins both ways: a swap whose consume never reached the server is
  given back at the next read (the under-count direction the design accepts). A stale client tier keeps its built-in limit until the subscription refresh corrects it
  (a lapsed client that still believes PRO reads 3 for that window). Reaches users after the function deploy (founder go) and the next web deploy / APK.
---

# Day-swap count was per device (OI-287, 1e852c)

## Root cause
`DaySwapAllowance.current` reads only the phone copy, and the only writers were the device's own swaps. The server's count (usage_counters) had no client read path
(RLS with no policy), so a second device, or a device after a sign-out wipe, read 0 used. Not a regression: the original design recorded it as accepted (OI-287).

## Fix
A read mode on `consume-day-swap` (own file, `read_mode.ts`; the handler branch returns before validation and the one `consume_quota` call) and
`DaySwapAllowance.refreshFromServer`, called from both restores and resume. Details: `lib/core/services/CLAUDE.md` row `day_swap_allowance`.

## Rollout
1. PR merge. 2. Founder go: deploy `consume-day-swap`; verify with a real user token that two reads return the same `used` and `usage_counters.updated_at` does not move.
3. Web deploy / APK; device check: swap on one device, open the other, the line matches.

## Deploy record (2026-12-09)
Founder's go in chat 2026-12-09. `consume-day-swap` v10 -> **v11** deployed from `main` at `cd8e6d999` (the merge of PR 487) with `node .claude/emit_payload.js consume-day-swap --auto` and
`node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl consume-day-swap <payload> true --yes` (6 files, 50,894 bytes, `verify_jwt` true, `ezbr_sha256` 008529c6...). Boot-verify: the gateway's
smoke call (no auth header) got its own 401; an anon-key call got the module's own sanitized 401 with a `request_id`, so the module booted and its auth layer answers. The real-token check
(two reads, `used` unchanged) was NOT run from the VPS: its `.env` holds no test-account login and no session was minted for a real account. It is the founder's device check (below) plus a read of
`usage_counters` for the founder's account before and after. Rollback: `node .claude/deploy_via_api.js --rollback consume-day-swap <sha> --dry-run` rebuilds the v10 payload from git first.
