---
bug_id: 3e8b5d
date: 2026-12-09
batch: swap-mark-on-done (founder 2026-12-09)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [7eebe2]
recurrence: "Not a recurrence. 7eebe2 made the swap a gold corner mark and kept rule D8 (a day swapped and then finished shows no mark). The founder swapped two days, finished both, and saw no mark; he asked to keep it so the user sees that he flexed the plan."
symptom: |
  Home calendar: two days were swapped and then completed; the gold swap mark was shown while the day was open (morning) and vanished once the workout was finished, because the mark's condition was isSwapped && !isCompleted.
concept: home_calendar_swap_mark
sot_registry_entry: not_applicable
writers:
  - { file: lib/core/services/day_swap/day_swap_rules.dart, method_or_widget: "the swap stamps is_swapped = true on the moved-to row (unchanged; completion does not clear it)", line: 243 }
readers:
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "CalendarWeekNotifier passes the row's raw is_swapped as cell.isSwapped", line: 96 }
  - { file: lib/features/home/widgets/weekly_calendar.dart, method_or_widget: "the day cell draws the mark when isSwapped", line: 169 }
hive_key_prefix: schedule_
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/weekly_calendar_swap_precedence_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: display only."
forbidden_patterns_checked:
  - { pattern: "isSwapped && !isCompleted", absent: true, scope: "lib/features/home/widgets/weekly_calendar.dart" }
proposed_fix: |
  The mark's condition is isSwapped alone. A done day shows its tick and the small gold swap mark in the top-right corner. Nothing else changed: the indicator never branches on the swap, the mark is the same 9 px gold Icons.swap_horiz.
regression_test_planned: |
  test/widgets/weekly_calendar_swap_precedence_test.dart: the completed AND swapped day now shows the check AND the swap_mark key. test/contracts/today_card_vs_calendar_strip_same_source_test.dart pins "if (isSwapped)" once and the absence of the old condition.
mutation_proof: |
  Rule 21: restored "isSwapped && !isCompleted" once (match count 1), ran both files: 2 tests red (the widget test and the source pin); the fix was then restored and the count of the fixed line checked (1).
impact_analysis: |
  One widget condition. is_swapped stays true on the row after completion (the writer does not clear it), so every finished moved day now shows the mark. The Today card and the streak rule do not read the mark.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "weekly_calendar.dart; swap precedence, one-rule and same-source tests green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The widget test seeds a completed row with is_swapped true and reads the drawn cell." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Swap mark kept on a finished day

Founder 2026-12-09: a swapped day that was finished should still show the swap mark. This replaces rule D8 of the day-swapper batch.
