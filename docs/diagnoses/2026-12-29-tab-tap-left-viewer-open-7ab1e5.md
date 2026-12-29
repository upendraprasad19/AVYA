---
bug_id: 7ab1e5
date: 2026-12-29
batch: tab-bar-home
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  Home, weight graph, tap on a photo ring: the photo viewer opens. A tap on Daily in the bottom bar does nothing. Found by the founder on a phone. A tap on another tab and back also showed a tab as it was left, not its first screen.
concept: What a tap on the bottom bar closes.
sot_registry_entry: tab_reset
writers:
  - { file: lib/features/home/widgets/home_weight_trend_card.dart, method: "onPhotoMarkerTap (pushes the viewer on the tab's navigator)", line: 124 }
readers:
  - { file: lib/core/router/app_router.dart, method_or_widget: "_MainShell (bottom bar handler)", line: 987 }
hive_key_prefix: null
hive_key_formula: null
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/tab_bar_home_behavioral_test.dart
related_bugs: []
recurrence: >
  No. docs/diagnoses/INDEX.md and the open-issues index searched for nav bar, bottom nav, tab root, goBranch and shell; no earlier case.
ist_handling: "none: no date is involved."
cross_account_guard: "unchanged: nothing is stored."
provider_invalidations: "none."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No popUntil on a tab that is not shown (it leaves go_router's saved list holding the popped page). No closing of an unmarked route (a dismissed readiness check-in starts the workout).
proposed_fix: >
  lib/core/router/tab_reset.dart. Switching tabs goes to the tab first and then closes its view-only routes. A tap on the current tab closes them and goes to the initial location, asking first on a changed form (Edit Profile, template builder, diet plan).
regression_test_planned: >
  tab_bar_home_behavioral_test.dart and one case in each of the three form screens' tests. Broken on purpose: popping before the switch (3 red), closing every route (2 red), no confirm (1 red).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "tab_reset.dart, app_router.dart, three form screens, the view-only marks; 228 targeted tests." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "nothing is stored." }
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
  Every user with a viewer, a sheet or a sub-page open. Nothing was lost; the tab bar did not respond or showed an old screen.
---

# A tap on the bottom bar left the photo viewer open

See the front matter and `docs/plans/tab-bar-home.md`.
