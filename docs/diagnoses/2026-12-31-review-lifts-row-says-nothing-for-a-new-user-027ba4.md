---
bug_id: 027ba4
date: 2026-12-31
batch: progress-review-six (OI-793, found in the browser check)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence: no earlier diagnose-doc names reviewPartNeeds or the parts list of the Progress Review."
symptom: |
  A new user opens the Progress Review. The list "What a review reads" says under every part what is missing, but the row Lifts has only its name.
concept: not_applicable
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/profile/services/captains_log.dart, method_or_widget: "liftProgressEntry: null while no weighted lift is logged", line: 403 }
readers:
  - { file: lib/features/profile/services/progress_review_text.dart, method_or_widget: "reviewPartNeeds: no entry gave no line", line: 142 }
hive_key_prefix: not_applicable
hive_key_formula: not_applicable
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/profile/progress_review_text_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: words on a screen."
forbidden_patterns_checked:
  - { pattern: "if (entry == null) return null; for the lifts part", absent: true }
proposed_fix: |
  With a log but no lift entry, the lifts part says the line the Captain's Log has for a lift that needs more (CaptainsLogCopy.liftsNeedsMore). Without a log nothing is said, as before.
regression_test_planned: |
  test/profile/progress_review_text_test.dart: an empty log gives the lifts line, no log gives null.
mutation_proof: |
  Rule 21: with the old "return null" back in place the test is red (1 test).
impact_analysis: |
  One pure function, one row of one list.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "progress_review_text.dart; the browser showed the empty row; the test is red without the fix." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored." }
---

# The lifts row says nothing for a new user
