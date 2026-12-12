---
bug_id: b4e8a2
date: 2026-12-12
batch: roadmap-now-label (founder web check 2026-12-12)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [c7d5a1, d214ed]
recurrence: "Not a recurrence. c7d5a1 and d214ed are about where the rank marker sits and the deployment number; neither touched the icon on the current phase card. Found on the founder's web screenshot while checking c7d5a1."
symptom: |
  Roadmap, Deployment 02 week 9 of 12: the Hypertrophy card, which is still running, showed a green check circle, while the finished Foundation and Strength cards of the same deployment showed nothing. The tick read as "finished". The founder chose to change it.
concept: roadmap_current_phase_card
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/train/screens/phase_roadmap_screen.dart, method_or_widget: "RoadmapBody passes isActive to each _PhaseBlock from the week (unchanged)", line: 339 }
readers:
  - { file: lib/features/train/screens/phase_roadmap_screen.dart, method_or_widget: "_PhaseBlock draws the trailing lock or current-phase mark", line: 601 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/features/train/phase_roadmap_deployment_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: display only."
forbidden_patterns_checked:
  - { pattern: "Icons.check_circle, size: 16", absent: true, scope: "lib/features/train/screens/phase_roadmap_screen.dart" }
proposed_fix: |
  The current phase card shows a small gold "NOW" label where the green check circle was. The gold border, the lock on a locked card (which still wins over the label) and the tick on a completed deployment line are unchanged. File kept at 800 lines, the screen-size limit.
regression_test_planned: |
  test/features/train/phase_roadmap_deployment_test.dart, group "current phase card": for each of the three phases exactly one "NOW", inside the card of that phase, and no check circle.
mutation_proof: |
  Rule 21: the test was run before the fix (1 red: no "NOW"). After the fix, "else if (isActive)" was changed to "else" once (grep count of the original then 0), so every card was labelled: 1 test red. The file was restored from a copy and the diff is the fix only.
impact_analysis: |
  One trailing widget on one screen. No stored value, provider, sync or server path changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "phase_roadmap_screen.dart; roadmap deployment, shell, pin and inventory tests green." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No read or write changed." }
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

# Current phase card: tick replaced by NOW

Founder 2026-12-12, from the web app: the running phase looked finished.
