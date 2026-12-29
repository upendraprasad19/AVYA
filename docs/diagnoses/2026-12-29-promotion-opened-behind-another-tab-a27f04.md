---
bug_id: a27f04
date: 2026-12-29
batch: first-month-1f
status: fixed
blast_radius: platform
symptom: |
  A promotion earned in a workout did not open on leaving the finish screen, and resuming the app on another tab cleared the stamp and pushed the celebration onto Home's hidden navigator, where its 30 s timer could close it unseen. Found by plan review, not reported.
concept: rank_floor_never_announced
sot_registry_entry: rank_floor_never_announced
writers:
  - { file: lib/core/services/rank_service.dart, method_or_widget: "evaluateAndPromote stamps the slot", line: 237 }
readers:
  - { file: lib/features/home/widgets/pending_promotion_gate.dart, method_or_widget: "_maybeShowPendingPromotion / _open", line: 93 }
hive_key_prefix: "userBox['pending_promotion_rank_code']"
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/first_month_promotion_gate_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: [rank_promotion_celebration_shown]
  failure: []
cross_account_guard: "a closed session reads as no stamp."
forbidden_patterns_checked:
  - { pattern: "a one-shot stamp consumed by a screen that is not visible", absent: true }
proposed_fix: |
  A gate round Home checks only while Home is in front with nothing over it (the tab, and every route above it), when that changes and on resume, and pushes on the root navigator with its own messenger. Home does not take the one-time freeze notice while a celebration is due; it says it after. Each stamp bumps a tick the gate hears, since the rank check can finish after Home is in front. The slot is cleared only in the frame that opens the celebration, so a Home that goes away or is covered in between loses nothing. The rank check awaits the network and can outlive a sign-out: before its local writes it now checks that the open boxes are still that account's (its rank fields and its stamp went into the next account's boxes).
regression_test_planned: |
  test/contracts/first_month_promotion_gate_behavioral_test.dart: behind another tab, under a sheet, under a dialog the stamp stays; Home opens it over the tab bar; a snack bar is neither drawn on it nor dropped.
mutation_proof: |
  Seventeen breaks on the final code (on-top check, tab check, walk past the own navigator, slot not cleared, branch navigator, floor rank, app messenger, check on becoming visible, tick not bumped, tick not heard, no frame asked, not counted open, count never falls, opening not set, onClosed, notice taken anyway, Home bypassing the hold), each turned a test red (2026-12-29). The last is held by a source pin: no test pumps HomeScreen. Five more after the code review (no on-top check at the opening, slot cleared at the check, the owner check always true, no guard before the rank fields, none before the stamp), each red; the last two are held by source pins, since the check needs a live server.
impact_analysis: |
  Home's celebration, and the local half of the rank check after an account switch.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "behavioral test green; breaks red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Same key." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Not a recurrence: 9aa2c1 added the reader; this is its visibility."
related_bugs: [9aa2c1, 8b1f3d]
---

# a27f04 - the celebration was used up behind another tab

Home stays mounted behind the other tabs. It now asks for a promotion only while it is shown.
