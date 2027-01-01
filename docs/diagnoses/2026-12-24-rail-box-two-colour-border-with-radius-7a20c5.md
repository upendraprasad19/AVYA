---
bug_id: 7a20c5
date: 2026-12-24
batch: oi720-rail-box
status: fixed
blast_radius: account
symptom: |
  In a debug build the streak-at-risk banner, the PRO expiry banner, the error line of the onboarding Plan screen and an important notification each report "A borderRadius can only be given on borders with uniform colors" on every paint. A release build draws their border with square corners over a rounded fill.
concept: rail_box_paint
sot_registry_entry: not_applicable
writers:
  - { file: lib/shared/widgets/wardroom/ward_rail_box.dart, method_or_widget: "WardRailBox.build: the one place that draws a rail in a second colour", line: 32 }
readers:
  - { file: lib/shared/widgets/streak_warning_banner.dart, method_or_widget: "StreakWarningBanner.build", line: 47 }
  - { file: lib/shared/widgets/subscription_expiry_banner.dart, method_or_widget: "SubscriptionExpiryBanner.build", line: 44 }
  - { file: lib/features/onboarding/screens/plan_screen.dart, method_or_widget: "_errorBanner", line: 314 }
  - { file: lib/features/profile/screens/notifications_screen.dart, method_or_widget: "_NotificationTile.build", line: 317 }
hive_key_prefix: none
hive_key_formula: "not applicable: display only"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/widgets/ward_rail_box_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: a pure render of values the caller already holds."
forbidden_patterns_checked:
  - { pattern: "BoxDecoration with borderRadius and a Border whose sides name two colours, anywhere in lib/", absent: true }
proposed_fix: |
  One widget, WardRailBox, draws the box with a border of one colour and the rail as a child on its left edge, clipped to the same corners. The content keeps its place to the pixel. The four places use it with the colours they had; the one report the streak banner's test allowed is no longer allowed.
regression_test_planned: |
  test/widgets/ward_rail_box_test.dart (geometry against the old border, three real callers painted with no report and with their colours, the Plan screen's error line as written, the painted pixels, a scan of lib/ for the shape) and test/widgets/streak_warning_banner_clock_test.dart (any report fails).
mutation_proof: |
  Eight mutants, each applied once and run over both files, all red: the streak banner put back as it was (7 tests), the Plan screen put back (1, the scan), the inset without the 1 px of the line (1), the stack without passthrough (1), a strip that stops early (1), a strip of a fixed width (1), a two-colour border inside the widget itself (all 10), a 2 px rail on a normal notification (1). After the first plan review nine more, all red: fill and line swapped in the widget, its corner dropped, the two expiry colours swapped, fill and line strengths swapped, another rail colour on the streak banner, another strength on the Plan screen's error line, fill and line swapped and another corner on a notification, and a new two-colour box written with the width before the colour (the scan). A tenth, the scan's own rule for a side without a line removed, is red too. After the second plan review five more, all red: the strip painted under the box, the clip off, the see-through line drawn twice on a normal notification (pixels are read for these), and two on the scan (comments cut inside a URL, `Border.symmetric` / `BorderDirectional` not read). After the code review five more, all red: a read notification as strong as an unread one, the two strengths swapped, the smallest rail width not asserted, and two on the scan (a side with `BorderStyle.none`, a box inside `/* */`).
impact_analysis: |
  Display only, four boxes. Release builds: the corners of the border are round now, as the fill already was. The rail covers the ends of the top and bottom line, where the old border met them at a slant (1 to 2 px). No text, colour, size or tap target changes.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "WardRailBox and its four callers; 13 of 13 tests of the two files green; dart analyze lib without error or warning." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored or read differently." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client -> server contract", status: not_applicable, evidence: "No contract touched." }
recurrence: "Yes: OBS-10 (diagnose e5c1a2, 2026-06-23) was the same shape on the Profile cards and was fixed there only. This time the shape has one widget and a scan of lib/ that fails on the next one written in place."
related_bugs: [e5c1a2, c4d704]
---

# 7a20c5 - A box with round corners and a rail in a second colour

## What happened
Flutter draws a border with a corner radius only when all its visible sides have one colour. Four boxes gave the left side a stronger colour to make a rail. A debug build throws on every paint; a release build silently draws square corners.

## Fix
`WardRailBox`: the border has one colour, the rail is a strip on top of it. OBS-10 had fixed the same shape on the Profile cards only; the scan in `ward_rail_box_test.dart` now fails on any new one written in place (a border held in a variable it does not see).
