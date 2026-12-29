---
bug_id: c41d7e
date: 2026-12-29
batch: first-month-1d
status: fixed
blast_radius: platform
symptom: |
  Code review of the unmerged next-workout card: leaving the finish screen while a picked time was saving left userProfileProvider on the old time, so a later Edit Profile save could write it back. Also the time list opened past its end for late times, the two links had small tap areas, and no test would see a second filled button.
concept: muster_to_profile_bridge
sot_registry_entry: muster_to_profile_bridge
writers:
  - { file: lib/features/train/widgets/next_workout_card.dart, method_or_widget: "NextWorkoutCard._pickTime", line: 90 }
readers:
  - { file: lib/features/profile/screens/edit_profile_screen.dart, method_or_widget: "initState seeds from userProfileProvider", line: 243 }
hive_key_prefix: "userBox['profile']"
hive_key_formula: "unchanged"
sync_methods: [syncProfileNow, pushSnapshot]
restore_methods: []
cloud_table: user_profile
cloud_columns: [preferred_workout_time]
contract_test_path: test/contracts/first_month_next_card_behavioral_test.dart
ist_handling: []
provider_invalidations: [userProfileProvider]
telemetry_op_types:
  success: []
  failure: [finish_time_save_failed]
cross_account_guard: "unchanged: the write goes through ProfileWriteService."
forbidden_patterns_checked:
  - { pattern: "a provider invalidation after a save gated on the widget still being mounted", absent: true }
proposed_fix: |
  Take the ProviderContainer before the first await and invalidate through it; clamp the list's first offset; give the links 44 px; pin one filled button.
regression_test_planned: |
  test/contracts/first_month_next_card_behavioral_test.dart: "leaving while the time is saved still refreshes the profile", "a late saved time opens the list at its end", the card test's tap sizes and filled button.
mutation_proof: |
  Four breaks (mounted-only invalidation, no clamp, 0 px link, SHARE filled), each turned one test red (2026-12-29).
impact_analysis: |
  The finish screen's card and links only.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "14 tests green; four breaks red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Same key and format." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Not a recurrence: found before merge in new code."
related_bugs: []
---

# c41d7e - the card's time save outlived the card

The refresh after the save ran only while the card was on screen. It now runs whether or not the user stayed.
