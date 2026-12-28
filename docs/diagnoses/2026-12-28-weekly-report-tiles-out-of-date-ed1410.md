---
bug_id: ed1410
date: 2026-12-28
batch: reports-order (OI-267)
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  Profile, REPORTS: the four tiles of the Weekly Report keep the numbers of their first reading. A meal, a weigh-in or a workout logged afterwards is not in them before the next day or the next start of the app. The big number of CALORIES and PROTEIN is today's, under the words "Last 7 days at a glance": 0 on a morning without a meal, whatever the week was.
concept: Who tells the tiles of the Weekly Report that something was logged.
sot_registry_entry: weekly_report_data
writers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "logMeal", line: 91 }
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise", line: 147 }
readers:
  - { file: lib/features/profile/providers/weekly_report_data_provider.dart, method_or_widget: "WeeklyReportDataNotifier.build", line: 55 }
  - { file: lib/features/profile/widgets/weekly_report_card.dart, method_or_widget: "_toggle and didChangeDependencies ask it anew, _content reads it", line: 57 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/profile/weekly_report_row_opens_test.dart
related_bugs: [b1bfea]
recurrence: >
  Yes, of the class "a provider that no log refreshes" (b1bfea closed the day-rollover half of the same provider). This time the reader asks, so a new call site cannot forget it.
ist_handling: "unchanged: the window's days come from istDateStr."
cross_account_guard: "unchanged: the provider watches authUserIdTokenProvider."
provider_invalidations: "weeklyReportDataProvider, by its one reader."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No invalidation at the call sites (the open entry counts more than fifteen). No subscription while the row is closed.
proposed_fix: >
  The report is a row that opens. Opening it, and coming back to the screen with it open, invalidates the provider. The two food tiles show the mean of the days with food logged, with the unit PER DAY (WeeklyReportSeries.perLoggedDay; the founder's yes of 2026-12-28).
regression_test_planned: >
  weekly_report_row_opens_test.dart; breaks on a copy are listed in docs/plans/reports-order.md.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "weekly_report_card.dart, profile_content.dart; the tests of the section and of the row." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "read only, by the provider as before; nothing is stored." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none involved." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "nothing is sent." }
impact_analysis: >
  Whoever looked at Profile once and logged something afterwards. Nothing was lost; the tiles were old.
---

# The tiles of the Weekly Report were out of date

See the front matter and `docs/plans/reports-order.md`.
