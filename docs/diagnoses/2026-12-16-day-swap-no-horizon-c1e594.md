---
bug_id: c1e594
date: 2026-12-16
batch: coach-one-rule-b1
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The server's consume-day-swap refuses to count a swap in a week more than 8 weeks ahead, but the app had no such limit: a
  swap there went through, the server answered an error the phone ignores, and the phone kept its +1 while the account was
  never charged (an uncounted swap). Reachable through a coach-scheduled template day (Train itself reaches about 6 weeks).
concept: >
  Rule 25 (coach and app use one rule), OI-594. Founder decision 2026-12-16: 8 weeks on both sides.
sot_registry_entry: day_swap_horizon
writers:
  - { file: lib/core/services/swap_service.dart, method: "swapDays refuses DaySwapRules.horizonRefusal right after the pair check, before the week lock, the write and the count", line: 526 }
  - { file: lib/core/services/swap_service.dart, method: "preview applies the same refusal in the same order", line: 482 }
readers:
  - { file: lib/core/services/day_swap/day_swap_rules.dart, method_or_widget: "swapHorizonOf / horizonRefusal / maxWeeksAhead, the app's rule", line: 98 }
  - { file: supabase/functions/consume-day-swap/logic.ts, method_or_widget: "validateWeekStart (MAX_WEEKS_AHEAD 8), unchanged", line: 53 }
  - { file: lib/core/services/day_swap/day_swap_copy.dart, method_or_widget: "_lockPhrase / errorFor: 'is more than 8 weeks ahead'", line: 251 }
hive_key_prefix: schedule_
hive_key_formula: "'schedule_' + istDate; a refused swap writes nothing."
sync_methods: [none]
restore_methods: [none]
cloud_table: usage_counters
cloud_columns: [quota_key, window_start, used]
contract_test_path: test/contracts/day_swap_horizon_parity_test.dart
related_bugs: [1e852c, e2b9d4, c1e597]
recurrence: >
  Rule-25 class (OI-538 4f inventory); also the day-swap allowance line (1e852c) where the phone and the server count one week.
ist_handling: >
  Both sides take the IST Monday: the app DaySwapRules.mondayOf on IST date strings, the server istWeekStartIso of now; the
  fixture holds now at 00:30 and 23:30 IST, where the UTC date differs.
cross_account_guard: not_applicable (a refusal before any read or write).
provider_invalidations: none (nothing is written).
telemetry_op_types: "the existing refusal event (reason code too_far_ahead)."
forbidden_patterns_checked: >
  A past week keeps the existing past lock (the horizon refuses only the far side); errorFor has an explicit tooFarAhead arm,
  not the fallthrough; no second Monday rule in the Deno test (istMondayDateStr).
proposed_fix: >
  DaySwapRules.maxWeeksAhead = 8, swapHorizonOf -> SwapHorizon {past, ok, tooFar} (the server's two refusals),
  horizonRefusal (tooFar only) used by swapDays and preview; DaySwapRefusal.tooFarAhead (code too_far_ahead, no picker label);
  copy "Wednesday is more than 8 weeks ahead. Nothing was changed." Server code unchanged.
regression_test_planned: >
  test/contracts/day_swap_horizon_parity_test.dart (12 fixture cases + the refusal shape),
  supabase/functions/consume-day-swap/horizon_fixture_test.ts, test/services/day_swap/day_swap_horizon_test.dart (9 weeks:
  refused, no write, no count, no plan push, copy; preview; 8 weeks swaps and counts once). MUTATION PROOF (self-attested,
  applied once, match count confirmed, restored): `days > 56` -> `>= 56`: 6 Dart tests red; the swapDays check removed: the
  behavioural test red (1).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "refusal in swapDays and preview; every DaySwapRefusal switch has the new arm (flutter analyze clean); test/services/day_swap/ 122 green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "behavioural test: the far rows are unchanged after the refusal." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "consume-day-swap code is unchanged; only a test is added. No deploy." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the OneSignal call is unchanged; only its text or audience is decided here." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives swapHorizonOf and validateWeekStart, including both refusals." }
impact_analysis: >
  Only a swap in a week more than 8 weeks ahead changes (refused, with one line); every reachable Train week is unaffected.
---

# Day swap: one 8-week horizon

See the front matter.
