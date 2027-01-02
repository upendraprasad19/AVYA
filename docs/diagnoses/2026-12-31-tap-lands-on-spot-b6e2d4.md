---
bug_id: b6e2d4
date: 2026-12-31
batch: tap-lands
status: fixed
blast_radius: account
symptom: |
  A tap on a nudge, card or button that asked for one thing (the Home body fat card first) opened the top of Edit Profile or Reports, and the user had to scroll and find it.
concept: tab_reset
sot_registry_entry: tab_reset
writers:
  - { file: lib/features/home/widgets/body_fat_prompt_slot.dart, method_or_widget: "BodyFatPromptSlot.onOpen", line: 35 }
  - { file: lib/core/router/landing.dart, method_or_widget: "openEditProfile / openReports", line: 75 }
readers:
  - { file: lib/shared/widgets/landing_anchor.dart, method_or_widget: "_LandingAnchorState._look", line: 39 }
hive_key_prefix: none
hive_key_formula: "none (navigation only)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/tap_lands_on_spot_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged; nothing is read or written"
forbidden_patterns_checked:
  - { pattern: "'/profile/edit' or 'editProfile' outside landing.dart and the router", absent: true }
proposed_fix: |
  One opener asks for a spot, the anchor of that spot scrolls itself into view; an open form with unsaved changes is shown again as it was left. Both screens build all their fields.
regression_test_planned: |
  test/contracts/tap_lands_on_spot_test.dart, test/profile/edit_profile_lands_on_spot_test.dart, test/profile/reports_lands_on_spot_test.dart
mutation_proof: |
  Removed the anchor's scroll: 7 red. No look when the anchor is built: 3 red. Never reuse an open form: 4 red. No unfocus: 1 red. After the code review: old untouched form reused, real form not registering, any anchor taking the request: 1 red each.
impact_analysis: |
  Every way into the profile form and into Reports from another screen. Taps that carry no spot open as before, except that a form with unsaved changes is shown again instead of a second one.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "the three tests above and the tests of every touched screen" }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "no request changed" }
recurrence: "Not a recurrence."
related_bugs: [c71d4e]
---

# b6e2d4

Reported by the founder on the web app, 2026-12-31. Plan `docs/plans/tap-lands.md`. Part 2 (notifications) needs server deploys and is a separate change.
