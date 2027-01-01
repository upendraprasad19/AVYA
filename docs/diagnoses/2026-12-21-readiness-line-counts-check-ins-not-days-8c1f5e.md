---
bug_id: 8c1f5e
date: 2026-12-21
batch: athlete-state AS2d (OI-725)
status: fixed
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence: no diagnose covers the Reports readiness card. The other readiness readers (deload, titration, plateau scan) already filter by days."
symptom: |
  Reports, Readiness card: the line says "(last 30 days)" but counts the newest 30 check-ins, however old. With a check-in every second day it covers two months; a user who stopped months ago still reads as checked in this month. Found by reading the code while planning AS2d; nobody reported it.
concept: readiness_daily
sot_registry_entry: readiness_daily
writers:
  - { file: lib/core/services/health_write_service.dart, method_or_widget: "logReadiness (one row a day, unchanged)", line: 127 }
readers:
  - { file: lib/features/profile/screens/reports_screen.dart, method_or_widget: "_buildReadinessTrend: history.take(30) (removed)", line: 591 }
hive_key_prefix: "readiness_"
hive_key_formula: "readiness_ + istDateStr(date), unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/profile/readiness_trend_card_test.dart
ist_handling:
  - { file: lib/features/profile/screens/reports_screen.dart, line: 443, fn: istTodayStr }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the card reads the signed-in user's own box through HealthReadService."
forbidden_patterns_checked:
  - { pattern: "take\\(30\\)", absent: true, scope: "lib/features/profile/screens/reports_screen.dart" }
proposed_fix: |
  The card moves out of reports_screen.dart into its own widget and counts the check-ins dated in the last 30 IST days (today included). The strip shows the newest 14 of those. With none in 30 days the card is not drawn, the rule it had for no check-in at all.
regression_test_planned: |
  test/profile/readiness_trend_card_test.dart: the window's two edges, a future, an empty and an impossible date; 40 check-ins on alternate days count 15; one check-in; only old ones draw nothing; Reports mounts the card with the whole history and the IST today.
mutation_proof: |
  Rule 21, seven mutants of readiness_trend_card.dart, each applied by an exact-match replace that hit once: 31 days, no upper bound, no lower bound, the strip not capped, the strip not reversed, the old take(30), the empty check on the whole history. All red. After the code review two more: a red day drawn green, a yellow one drawn red. Both red.
impact_analysis: |
  Display only. A user with check-ins older than 30 days sees fewer counted, or no card. No stored, synced or coach value changes. The card now takes the full width, like the cards around it; it used to shrink to its content. A Reports screen left open past midnight keeps the window of the day it was built on until it is built again.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "readiness_trend_card.dart; 4 tests green, 7 mutants red." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "readiness_<date> rows are read as before; one row a day, the date inside it." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "No stored or sent value changes." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No stored or sent value changes." }
---

# The Reports readiness line counted check-ins, not days

`history.take(30)` is thirty rows, not thirty days. The two agree only for someone who checks in every day.
