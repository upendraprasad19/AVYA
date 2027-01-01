---
bug_id: 3e7b1d
date: 2026-12-14
batch: number-field 3a-1 (founder 2026-12-14, research on every number field; found by the PR 520 B-pass)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [9a4e2b, 3f8d1c]
recurrence: "Not a recurrence of an onboarding target bug: a grep for 'clamp(40' / '40.0, 250' / '40..250' over docs/diagnoses (2026-12-14) finds nothing; the target-weight diagnoses (a7d3e9 goal change, 8b48f1 maintain callout, a91d4f target reached) are about the goal rule, not the range. It is the class this programme keeps finding: a typed number silently moved into a range (the finish dialog 90 s -> 59, the diet portion 5000 g -> 2000, the water target snapping, 3f8d1c)."
symptom: |
  Onboarding > Stats: a TYPED target outside 40..250 kg was saved as 40 or 250 with no message, on every goal. On Cut, a typed 25 passes the goal rule (below the weight) and was saved as 40, which can be ABOVE the weight. On recomp/strength (no goal rule), a typed 0, 999 or a lone "." continued, the "." as the current weight. Found by the PR 520 B-pass (2026-12-14), not reported by a user.
concept: goal_target_weight_agreement
sot_registry_entry: goal_target_weight_agreement
writers:
  - { file: lib/features/onboarding/screens/stats_screen.dart, method_or_widget: "_onCalibrate: resolvedTarget = (targetWeight ?? weight).clamp(40.0, 250.0) into the route extra target_weight_kg", line: 534 }
readers:
  - { file: lib/features/onboarding/screens/plan_screen.dart, method_or_widget: "_computeTargets / _onReportForDuty: suppliedTarget.clamp(40.0, 250.0)", line: 489 }
hive_key_prefix: not_applicable
hive_key_formula: "route extra only until completeOnboarding writes the profile (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/onboarding/stats_screen_empty_fields_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not involved: route extras within one onboarding session."
forbidden_patterns_checked:
  - { pattern: "a typed target reaching the 40..250 clamp outside that range", absent: true, scope: "lib/features/onboarding/screens/stats_screen.dart" }
proposed_fix: |
  `_onCalibrate` refuses a TYPED target that does not parse or lies outside 40..250 kg with the snackbar "Enter a target between 40 and 250 kg", after the weight and height checks and before the goal rule. The range is the one onboarding and the plan screen actually store (both clamp to 40..250), so the clamp is now a no-op for a typed value; an empty target still takes the suggestion, which `seedTargetWeight` already clamps into 40..250. Edit Profile's typing range for the target is 30..300; which single range both screens should use is a product decision, filed as an OI for the founder (not changed here). Consequence stated: on Cut at a weight of 30..40 kg no target can satisfy both rules, so CONTINUE is refused; before, the saved target was 40, above the weight, contradicting the goal.
  Same commit, from the same B-pass (F5/F6, this PR's own code): `_suggestion()` is withheld unless the typed weight is one CONTINUE accepts (30..300), so a half-typed "7" no longer shows `SUGGESTED 40.0`.
regression_test_planned: |
  test/onboarding/stats_screen_empty_fields_test.dart (behavioural, through the screen and the router): typed targets 0, 39.9, 250.5 and "." are refused with the snackbar and nothing is committed; 40 and 250 continue as typed; a half-typed "7" shows no suggestion. Same file, the B-pass test gaps: weight 29.9 / 300.5 and height 99 / 251 refused; Build at 250 kg commits nothing; a legacy target with no seeded_for_goal shows as text; BACK carries the typed height.
mutation_proof: |
  Rule 21, 12 mutants in a git archive copy, each replacement asserted to hit once, run against stats_screen_empty_fields_test.dart + stats_target_weight_popup_test.dart: target check removed (1 red), target floor 39 (1 red), target ceiling 251 (1 red), suggestion back to `weight <= 0` (1 red), weight floor 29 / ceiling 301 and height floor 99 / ceiling 251 (1 red each), suggestion check Cut-only (1 red), legacy keep clause dropped (1 red), BACK height constant 175.0 (1 red). One mutant (null target accepted) failed to compile and is not counted; the "." case covers that path.
impact_analysis: |
  Client only, onboarding Stats. A typed target is now saved exactly as typed or refused with a message. No stored data changes. Not verified here: the snackbar on a real phone (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "stats_screen.dart; every StatsScreen test (5 files, 39 tests) green." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Route extras only; completeOnboarding unchanged." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1)." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Onboarding: a typed target outside 40–250 kg was silently saved as 40 or 250

`_onCalibrate` clamped the target into 40..250 after the goal rule, so a typed
25 on a Cut was saved as 40 (above a 35 kg weight), and on recomp any number
went through. A typed target outside 40..250 is now refused with a message.
