---
bug_id: 7eebe2
date: 2026-12-08
batch: oi287-swap-allowance-read (founder web observations 2026-12-08, obs 2)
status: fixed
blast_radius: feature
symptom: >-
  On the Home weekly calendar a swapped day showed a blue system emoji (U+1F504) in place of the dumbbell; it ignores the gold theme. A day that was swapped
  and then completed kept the mark under the new design (found by this batch's new test before it shipped).
concept: home_calendar_swap_mark
sot_registry_entry: none (display rule; documented in lib/features/home/CLAUDE.md row "Day-swap mark")
writers:
  - { file: lib/features/home/providers/home_provider.dart, method: "CalendarWeekNotifier.build (cell.isSwapped = the row's RAW is_swapped)", line: 96 }
readers:
  - { file: lib/features/home/widgets/weekly_calendar.dart, method_or_widget: "_buildIndicator (returned the emoji instead of the day's indicator); the cell Stack (the corner mark)", line: 185 }
hive_key_prefix: schedule_
hive_key_formula: "workoutBox['schedule_<IST date>']['is_swapped']"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/weekly_calendar_swap_precedence_test.dart
ist_handling:
  - { file: lib/features/home/widgets/weekly_calendar.dart, line: 168, fn: "the mark's key uses istDateStr(day)" }
provider_invalidations: "None: the strip already rebuilds from calendarWeekProvider."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a: display of the open session's rows."
forbidden_patterns_checked:
  - { pattern: "\\u{1F504}", absent: true, scope: "lib/features/home/widgets/weekly_calendar.dart" }
proposed_fix: >-
  Founder decision (chat 2026-12-08): the day keeps its own indicator; a small gold Icons.swap_horiz sits in the cell's top-right corner (Stack with
  StackFit.passthrough, so the cell lays out exactly as before). The mark's own condition is isSwapped && !isCompleted: the cell flag is the RAW row field, not
  DaySwapRules.isMoved as lib/features/home/CLAUDE.md claimed, so DONE winning has to live at the mark. _buildIndicator no longer branches on the swap.
regression_test_planned:
  - test/widgets/weekly_calendar_swap_precedence_test.dart (dumbbell + gold mark, rest dash + mark, done = check and no mark, the number's centre unchanged)
  - test/widgets/weekly_calendar_one_rule_test.dart (a past swapped day not done: missed tint, missed mark, swap mark)
  - test/contracts/today_card_vs_calendar_strip_same_source_test.dart (source: the indicator never branches on the swap, DONE wins at the mark)
  MUTATION PROOF (self-attested): the !isCompleted guard dropped (1 test red); the Stack's passthrough and alignment removed (the centre test red). Applied (grep count) and restored.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "weekly_calendar.dart; the three calendar test files pass (16 tests)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the tests write real schedule rows with is_swapped and read the strip." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "display only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "display only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "display only." }
related_bugs:
  - c7e3a9  # the Home insight after a day swap: the same strip's swap display
recurrence: >
  Not a recurrence. The D8 rule (DONE wins over the swap marker) is kept; its home moved from the indicator's branch order to the mark's own condition.
impact_analysis: >-
  A moved day keeps its dumbbell, dash or missed mark and shows a gold corner mark; a completed day shows only the check. Reaches users with the next web deploy / APK.
---

# Home calendar swap mark replaced the day's symbol (7eebe2)

The cell drew a system emoji instead of its own indicator. Now the indicator stays and a gold corner mark shows the swap; a completed day shows no mark.
