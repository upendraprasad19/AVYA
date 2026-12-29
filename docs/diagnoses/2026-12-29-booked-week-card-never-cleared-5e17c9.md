---
bug_id: 5e17c9
date: 2026-12-29
batch: first-month-1e
status: fixed
blast_radius: platform
symptom: |
  Code review of the unmerged after-week-4 card: once the extra week was booked, Home said "Your extra week is booked" for as long as the app ran (Home stays alive), and every later finish screen showed it instead of the next workout. The button also gave no sign while the week was being written.
concept: hold_week_marker
sot_registry_entry: hold_week_marker
writers:
  - { file: lib/features/train/providers/week_offer_provider.dart, method_or_widget: "WeekBooked.mark", line: 59 }
readers:
  - { file: lib/features/train/widgets/week_offer_card.dart, method_or_widget: "build", line: 40 }
hive_key_prefix: none
hive_key_formula: "none (in memory)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/first_month_week_offer_behavioral_test.dart
ist_handling: ["the booked state ends at the IST midnight that starts the booked week"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [week_offer_write_failed]
cross_account_guard: "the flag watches the signed-in user."
forbidden_patterns_checked:
  - { pattern: "an autoDispose flag with no expiry watched by a screen that never leaves", absent: true }
proposed_fix: |
  Keep the booked week's Monday per surface; show "booked" only until that day and never for PRO; disable the button while writing.
regression_test_planned: |
  test/contracts/first_month_week_offer_behavioral_test.dart: the Home case past its Monday, the PRO case, the waiting-button case.
mutation_proof: |
  Four breaks (no expiry, no PRO check, button live, one surface for both), each turned a test red (2026-12-29).
impact_analysis: |
  The week-offer card only.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "15 tests green; four breaks red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Not a recurrence: found before merge in new code."
related_bugs: []
---

# 5e17c9 - "booked" outlived the booking

The flag had no end. It now ends when the booked week starts.
