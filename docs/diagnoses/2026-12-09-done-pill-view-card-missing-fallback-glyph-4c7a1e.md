---
bug_id: 4c7a1e
date: 2026-12-09
batch: done-card-fit (founder web check of PR 488, 2026-12-09)
status: fixed
blast_radius: feature
symptom: >-
  On the deployed web app the Home Today card's DONE pill (130 px wide) showed only "DONE": the VIEW CARD part was missing, although the pill still opened the
  workout card. The founder had asked for DONE and VIEW CARD on one row in one button.
concept: home_today_card_cta
sot_registry_entry: none (display rule; documented in lib/features/home/CLAUDE.md "Today's Workout Card - Completed State")
writers:
  - { file: lib/features/home/widgets/today_workout_card.dart, method: "_DoneLabel.build (measures the row and decides whether VIEW CARD is drawn, the 0.8 floor of 9b4d3e)", line: 490 }
readers:
  - { file: lib/features/home/widgets/today_workout_card.dart, method_or_widget: "_DoneLabel (the row it draws), _HeroCta (the done branch)", line: 346 }
hive_key_prefix: none
hive_key_formula: "none: display only"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/widgets/today_workout_card_view_card_button_test.dart
ist_handling:
  - { file: lib/features/home/widgets/today_workout_card.dart, line: 346, fn: "not applicable: no date logic in this change" }
provider_invalidations: "None."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a: display only."
forbidden_patterns_checked:
  - { pattern: "✓", absent: true, scope: "the DONE pill of lib/features/home/widgets/today_workout_card.dart" }
proposed_fix: >-
  Measured, not guessed: the real JetBrains Mono file (Google Fonts, parsed by hand: cmap and hmtx) has NO "✓" glyph, and every letter and the arrow "→" are exactly 0.6 em
  wide. So the "✓ DONE" row of 9b4d3e mixed JetBrains Mono with whatever fallback font the browser picked for the check mark. At the founder's 114 px inside the pill the
  row needs about 123 px with the real widths (a scale of 0.93, well above the 0.8 floor), so the floor must have been fed a wrong measure: the fallback glyph's line height
  (read by the height ratio of the floor), or a measurement taken before the fonts were loaded (the keep or drop decision is made in a LayoutBuilder and not re-run when
  GoogleFonts finishes loading; this was the "accepted" item of the round-2 review of 9b4d3e). The device cause is NOT proven from here (no web device on the VPS); the fix removes the
  unknown: the check is now an Icons.check (13 px, like START's play icon), so the row is icon + "DONE" + "VIEW CARD →", all of exactly known size, the row is centre-aligned,
  and the pure width function `doneLabelWidth` is shared by the build and the tests. A later font load changes widths only slightly (the fallback is about as wide as JetBrains
  Mono), and the FittedBox still prevents overflow.
regression_test_planned:
  - test/widgets/today_workout_card_view_card_button_test.dart ("the real font at the founder's 130 px pill: VIEW CARD is drawn" computes the row from the REAL advances (0.6 em, a 13 px icon, a 12 px line of about 15.8 px) through the production width function and the floor, and pins the boundary: a 116 px pill draws it, a 112 px pill drops it; "the check mark is an icon, never the font-less glyph"; a presence-only source pin that the build measures with `doneLabelWidth`)
  MUTATION PROOF (self-attested, each applied by grep count and restored): the glyph put back instead of the icon (1 red); the icon width left out of `doneLabelWidth` (1 red); the build measuring with the word width alone (red, through the source pin; the widget tests cannot see it because the test font is wider than the real one).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "today_workout_card.dart; the card test (20) passes; flutter analyze clean." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "display only." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "display only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "display only." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "display only." }
related_bugs:
  - 9b4d3e  # the one-pill change whose 0.8 floor dropped VIEW CARD here
  - 60e11c  # the "VIE..." clipping that started the card's layout work
recurrence: >
  A consequence of 9b4d3e. Its round-2 review flagged the font-load re-decision (P3, accepted with a reasoned argument that it was bounded and healed at the next rebuild); the
  founder's screenshot shows the accepted risk was not harmless at the first view. Lesson: a keep-or-drop decision made from a text measurement needs a measurement that cannot
  change (a glyph the font has, an icon), not an argument that it heals.
impact_analysis: >-
  The DONE pill shows the check icon, DONE and VIEW CARD on one row at the founder's width and anywhere a pill is at least 114 px wide at normal text size; below that VIEW CARD is
  left out and the pill still opens the card. Reaches users with the next web deploy / APK; the founder's re-check on the web app confirms it (a hard reload).
---

# VIEW CARD missing from the DONE pill (4c7a1e)

The "✓" glyph is not in JetBrains Mono, so the row mixed in a fallback font and the 0.8 floor dropped VIEW CARD at a normal width. The check is now an icon and the row's size is exact.
