---
bug_id: 9b4d3e
date: 2026-12-09
batch: done-card-one-button (founder web observation 2026-12-09, follow-up to 60e11c obs 5)
status: fixed
blast_radius: feature
symptom: >-
  On the Home Today card (web, half-width card) a finished day showed the gold DONE chip with VIEW CARD as a second line underneath, so it read as two
  rows. The founder had asked for DONE and VIEW CARD to be ONE button on one row, DONE a bit larger, VIEW CARD smaller, and for the DONE state to match
  the START button.
concept: home_today_card_cta
sot_registry_entry: none (display rule; documented in lib/features/home/CLAUDE.md "Today's Workout Card - Completed State")
writers:
  - { file: lib/features/home/screens/home_screen.dart, method: "_buildTodayRow (passes onViewCard only when a workout card can be built)", line: 937 }
readers:
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "_HeroCta (the done and start branches), _CtaPill (the one shared pill)", line: 346 }
hive_key_prefix: none
hive_key_formula: "none: display only"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/today_workout_card_view_card_button_test.dart
ist_handling:
  - { file: lib/features/home/widgets/today_workout_card.dart, line: 346, fn: "not applicable: no date logic in this change" }
provider_invalidations: "None: the card already rebuilds from todayWorkoutProvider."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a: display of the open session's row."
forbidden_patterns_checked:
  - { pattern: "OutlinedButton", absent: true, scope: "lib/features/home/widgets/today_workout_card.dart" }
proposed_fix: >-
  Founder decision (chat 2026-12-09): ONE gold pill, one row. DONE and START / RESUME share a private pill ([_CtaPill]: full width, 8 px side padding, a FIXED 18 px
  content height so both are exactly 36 px tall at any text size, the same fill and 2 px corner). Inside the DONE pill [_DoneLabel] draws a 12 px "DONE" and a 9 px
  "VIEW CARD" beside it in a FittedBox(scaleDown) row, but never below a 0.8 scale, by width OR height (the FittedBox scale is the smaller of the two ratios, so a large OS text size is
  caught by the pill's fixed height before it is caught by width): when the pill cannot hold that (a small phone, a large OS text size; the
  rule counts the text scale) the VIEW CARD part is left out and the pill stays the button (same screen-reader label). START's row scales down the same way. With
  no card to open the pill is plain and VIEW CARD is not drawn. Semantics unchanged ("Done. View workout card" button). The 36 px height equals the old START
  (reviewer P3, accepted: a taller START would change a button the founder did not ask to change).
  Found by the review of this diff (P2, all folded): a plain FittedBox could shrink VIEW CARD to unreadable specks (the 0.8 floor), START was not scaled and
  could differ in height at large text (the shared fixed height and START's FittedBox), and the first draft's new tests could not see either. Found by the new tests
  while folding: a LayoutBuilder under the card's IntrinsicHeight crashes layout, so the fixed content height is also what answers that query.
  Round 2 of the review (P3s, folded): the 0.8 floor first measured width only (large text on a wide card was still drawn below 0.8 by height: now both
  ratios count); the test cases for a wide card at x2 text, a narrow card at x3 text and the floor's height boundary were added. ACCEPTED with evidence: (1) the
  keep/drop decision is made in a LayoutBuilder and is not re-run when GoogleFonts finishes loading (Flutter's `systemFonts` notifier fires only on a platform
  'fontsChange' message, services/font_loader.dart does not send one); the first frame can measure with the fallback font, which is about as wide as JetBrains Mono,
  the FittedBox still prevents any overflow, and the decision is re-made at the next rebuild of the pill (Home rebuilds on every provider change); (2) the pill's tap
  height is 36 px, the old START's; (3) right-to-left order is not pinned (the app is English, left-to-right only); (4) the real JetBrains Mono line height cannot be
  asserted in a widget test (the test font is a 1 em box), so the pill's 18 px content height is reasoned (12 px x about 1.3 = about 16 px), not measured.
regression_test_planned:
  - test/widgets/today_workout_card_view_card_button_test.dart (one row inside one pill at 520 and 460 px with an effective scale of at least 0.8; the floor counts the height: a 1200 px card at text x2 drops VIEW CARD; at 340, 300 and 200 px VIEW CARD is dropped and the pill still opens the card from its corners; the floor counts the OS text size; DONE larger than VIEW CARD; the DONE, START and RESUME pills match in width, height, fill and corner at text x1, x2 and x3; the 0.8 boundary itself)
  MUTATION PROOF (self-attested, each applied by grep count and restored, none a compile error): the height ratio ignored, the larger ratio used, the row height passed as 0, and the available height ignored (each reddens the wide-card text test, 1 to 3 red); floor 0.8 to 0 (2 red); floor boundary >= to > (1 red); floor ignoring the text scale (survived the first tests, 1 red after the text-scale test was added); fixed content height removed (12 red, the IntrinsicHeight crash); START without its FittedBox (1 red); DONE without its FittedBox (3 red); VIEW CARD under DONE as a column (1 red). The widths in the tests are for the test font (Ahem, wider than JetBrains Mono), chosen by the card's own rule.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "today_workout_card.dart; the card test (17), today_card_done_numbers_behavioral_test, start_button_inventory_test and session_estimate_display_test pass; flutter analyze of the whole project clean." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "display only." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "display only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "display only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No function in this batch." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "display only." }
related_bugs:
  - 60e11c  # the previous step of the same card: DONE became the button, VIEW CARD a line under it
recurrence: >
  Not a recurrence of a defect; a design step on 60e11c. That step fixed the "VIE..." clipping by moving VIEW CARD under the chip, which the founder then
  read as a second row. The test that pinned "under the chip" is replaced by one that pins one row inside one pill.
impact_analysis: >-
  The completed Today card shows one gold pill "DONE  VIEW CARD" the same size as START; a tap anywhere on it opens the workout card. Reaches users with the
  next web deploy / APK.
---

# DONE and VIEW CARD were two rows (9b4d3e)

The completed Today card drew the chip and a VIEW CARD line under it. Now both are inside one pill, one row, sharing the START pill's shape.
